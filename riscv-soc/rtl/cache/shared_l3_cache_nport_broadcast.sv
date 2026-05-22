module shared_l3_cache_nport_broadcast #(
    parameter int NUM_PORTS = 16,
    parameter int CACHE_SIZE = 131072,
    parameter int WAYS       = 8,
    parameter int LINE_SIZE  = 16,
    parameter logic [63:0] INV_BASE = 64'h0,
    parameter logic [63:0] INV_SIZE = 64'h0400_0000,
    parameter logic [63:0] CPU_ADDR_BASE = 64'h0000_0000_8000_0000
) (
    input  logic                    clk,
    input  logic                    rst_n,

    input  logic [63:0]             cpu_araddr [NUM_PORTS],
    input  logic [NUM_PORTS-1:0]    cpu_arvalid,
    output logic [NUM_PORTS-1:0]    cpu_arready,
    output logic [127:0]            cpu_rdata [NUM_PORTS],
    output logic [NUM_PORTS-1:0]    cpu_rvalid,
    input  logic [NUM_PORTS-1:0]    cpu_rready,
    input  logic [63:0]             cpu_awaddr [NUM_PORTS],
    input  logic [NUM_PORTS-1:0]    cpu_awvalid,
    output logic [NUM_PORTS-1:0]    cpu_awready,
    input  logic [127:0]            cpu_wdata [NUM_PORTS],
    input  logic [15:0]             cpu_wstrb [NUM_PORTS],
    input  logic [NUM_PORTS-1:0]    cpu_wvalid,
    output logic [NUM_PORTS-1:0]    cpu_wready,
    output logic [NUM_PORTS-1:0]    cpu_bvalid,
    input  logic [NUM_PORTS-1:0]    cpu_bready,

    output logic [NUM_PORTS-1:0]    cpu_inv_valid,
    output logic [63:0]             cpu_inv_addr [NUM_PORTS],
    input  logic [NUM_PORTS-1:0]    cpu_inv_ready,
    input  logic [NUM_PORTS-1:0]    cpu_inv_enable,

    output logic [63:0]             mem_araddr,
    output logic                    mem_arvalid,
    input  logic                    mem_arready,
    input  logic [127:0]            mem_rdata,
    input  logic                    mem_rvalid,
    output logic                    mem_rready,
    output logic [63:0]             mem_awaddr,
    output logic                    mem_awvalid,
    input  logic                    mem_awready,
    output logic [127:0]            mem_wdata,
    output logic [15:0]             mem_wstrb,
    output logic                    mem_wvalid,
    input  logic                    mem_wready,
    input  logic                    mem_bvalid,
    output logic                    mem_bready
);

    localparam int PORT_W = (NUM_PORTS <= 1) ? 1 : $clog2(NUM_PORTS);

    typedef enum logic [1:0] {
        ARB_IDLE,
        ARB_INV,
        ARB_BUSY
    } arb_state_e;

    arb_state_e arb_state;
    logic [PORT_W-1:0] active_port;
    logic [PORT_W-1:0] rr_turn;
    logic              active_is_write;
    logic [63:0]       pending_inv_addr;
    logic [NUM_PORTS-1:0] inv_pending_mask;

    logic              grant_valid;
    logic [PORT_W-1:0] grant_port;
    logic              grant_is_write;
    logic              grant_needs_inv;
    logic [NUM_PORTS-1:0] grant_inv_mask;

    logic [63:0]  l3_cpu_araddr;
    logic         l3_cpu_arvalid;
    logic         l3_cpu_arready;
    logic [127:0] l3_cpu_rdata;
    logic         l3_cpu_rvalid;
    logic         l3_cpu_rready;
    logic [63:0]  l3_cpu_awaddr;
    logic         l3_cpu_awvalid;
    logic         l3_cpu_awready;
    logic [127:0] l3_cpu_wdata;
    logic [15:0]  l3_cpu_wstrb;
    logic         l3_cpu_wvalid;
    logic         l3_cpu_wready;
    logic         l3_cpu_bvalid;
    logic         l3_cpu_bready;

    function automatic logic is_inv_addr(input logic [63:0] addr);
        begin
            is_inv_addr = (addr >= INV_BASE) && (addr < (INV_BASE + INV_SIZE));
        end
    endfunction

    function automatic [PORT_W-1:0] next_port(input [PORT_W-1:0] cur);
        begin
            if (cur == NUM_PORTS-1)
                next_port = '0;
            else
                next_port = cur + {{(PORT_W-1){1'b0}}, 1'b1};
        end
    endfunction

    function automatic [NUM_PORTS-1:0] all_other_ports_mask(input [PORT_W-1:0] port);
        begin
            all_other_ports_mask = {NUM_PORTS{1'b1}};
            all_other_ports_mask[port] = 1'b0;
        end
    endfunction

    integer i;
    integer step;
    integer idx;
    logic [NUM_PORTS-1:0] next_inv_mask;

    always_comb begin
        grant_valid = 1'b0;
        grant_port = rr_turn;
        grant_is_write = 1'b0;
        grant_needs_inv = 1'b0;

        for (step = 0; step < NUM_PORTS; step = step + 1) begin
            idx = rr_turn + step;
            if (idx >= NUM_PORTS)
                idx = idx - NUM_PORTS;
            if (!grant_valid && (cpu_awvalid[idx] || cpu_arvalid[idx])) begin
                grant_valid = 1'b1;
                grant_port = idx[PORT_W-1:0];
                grant_is_write = cpu_awvalid[idx];
                grant_needs_inv = cpu_awvalid[idx] && is_inv_addr(cpu_awaddr[idx]);
            end
        end
    end

    // During early boot we may temporarily exclude parked harts from the
    // coherence fanout so single-hart Linux init does not pay an invalidate
    // round-trip for every shared-L3 writeback. Once a hart enters the Linux
    // S-mode path, the testbench raises cpu_inv_enable for that port and it
    // rejoins the normal broadcast domain.
    assign grant_inv_mask = cpu_inv_enable & all_other_ports_mask(grant_port);

    always_comb begin
        cpu_arready = '0;
        cpu_awready = '0;
        cpu_wready  = '0;
        cpu_rvalid  = '0;
        cpu_bvalid  = '0;

        for (i = 0; i < NUM_PORTS; i = i + 1) begin
            cpu_rdata[i] = l3_cpu_rdata;
            cpu_inv_addr[i] = pending_inv_addr;
            cpu_inv_valid[i] = (arb_state == ARB_INV) && inv_pending_mask[i];
        end

        if (arb_state == ARB_BUSY) begin
            if (active_is_write) begin
                cpu_awready[active_port] = l3_cpu_awready;
                cpu_wready[active_port]  = l3_cpu_wready;
                cpu_bvalid[active_port]  = l3_cpu_bvalid;
            end else begin
                cpu_arready[active_port] = l3_cpu_arready;
                cpu_rvalid[active_port]  = l3_cpu_rvalid;
            end
        end
    end

    assign l3_cpu_araddr  = cpu_araddr[active_port];
    assign l3_cpu_arvalid = (arb_state == ARB_BUSY) && !active_is_write && cpu_arvalid[active_port];
    assign l3_cpu_rready  = (arb_state == ARB_BUSY) && !active_is_write && cpu_rready[active_port];
    assign l3_cpu_awaddr  = cpu_awaddr[active_port];
    assign l3_cpu_awvalid = (arb_state == ARB_BUSY) &&  active_is_write && cpu_awvalid[active_port];
    assign l3_cpu_wdata   = cpu_wdata[active_port];
    assign l3_cpu_wstrb   = cpu_wstrb[active_port];
    assign l3_cpu_wvalid  = (arb_state == ARB_BUSY) &&  active_is_write && cpu_wvalid[active_port];
    assign l3_cpu_bready  = (arb_state == ARB_BUSY) &&  active_is_write && cpu_bready[active_port];

    l3cache #(
        .CACHE_SIZE(CACHE_SIZE),
        .WAYS(WAYS),
        .LINE_SIZE(LINE_SIZE)
    ) u_shared_l3 (
        .clk(clk),
        .rst_n(rst_n),
        .cpu_araddr(l3_cpu_araddr),
        .cpu_arvalid(l3_cpu_arvalid),
        .cpu_arready(l3_cpu_arready),
        .cpu_rdata(l3_cpu_rdata),
        .cpu_rvalid(l3_cpu_rvalid),
        .cpu_rready(l3_cpu_rready),
        .cpu_awaddr(l3_cpu_awaddr),
        .cpu_awvalid(l3_cpu_awvalid),
        .cpu_awready(l3_cpu_awready),
        .cpu_wdata(l3_cpu_wdata),
        .cpu_wstrb(l3_cpu_wstrb),
        .cpu_wvalid(l3_cpu_wvalid),
        .cpu_wready(l3_cpu_wready),
        .cpu_bvalid(l3_cpu_bvalid),
        .cpu_bready(l3_cpu_bready),
        .mem_araddr(mem_araddr),
        .mem_arvalid(mem_arvalid),
        .mem_arready(mem_arready),
        .mem_rdata(mem_rdata),
        .mem_rvalid(mem_rvalid),
        .mem_rready(mem_rready),
        .mem_awaddr(mem_awaddr),
        .mem_awvalid(mem_awvalid),
        .mem_awready(mem_awready),
        .mem_wdata(mem_wdata),
        .mem_wstrb(mem_wstrb),
        .mem_wvalid(mem_wvalid),
        .mem_wready(mem_wready),
        .mem_bvalid(mem_bvalid),
        .mem_bready(mem_bready),
        .snp_inv_valid(1'b0),
        .snp_inv_addr(64'h0),
        .snp_inv_ready()
    );

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            arb_state        <= ARB_IDLE;
            active_port      <= '0;
            rr_turn          <= '0;
            active_is_write  <= 1'b0;
            pending_inv_addr <= '0;
            inv_pending_mask <= '0;
        end else begin
            case (arb_state)
                ARB_IDLE: begin
                    if (grant_valid) begin
                        active_port      <= grant_port;
                        active_is_write  <= grant_is_write;
                        pending_inv_addr <= CPU_ADDR_BASE + {cpu_awaddr[grant_port][63:4], 4'b0};
                        if (grant_needs_inv) begin
                            inv_pending_mask <= grant_inv_mask;
                            arb_state <= (grant_inv_mask == '0) ? ARB_BUSY : ARB_INV;
                        end else begin
                            inv_pending_mask <= '0;
                            arb_state <= ARB_BUSY;
                        end
                    end
                end

                ARB_INV: begin
                    next_inv_mask = inv_pending_mask & ~cpu_inv_ready;
                    inv_pending_mask <= next_inv_mask;
                    if (next_inv_mask == '0)
                        arb_state <= ARB_BUSY;
                end

                ARB_BUSY: begin
                    if (!active_is_write) begin
                        if (l3_cpu_rvalid && cpu_rready[active_port]) begin
                            arb_state <= ARB_IDLE;
                            rr_turn   <= next_port(active_port);
                        end
                    end else begin
                        if (l3_cpu_bvalid && cpu_bready[active_port]) begin
                            arb_state <= ARB_IDLE;
                            rr_turn   <= next_port(active_port);
                        end
                    end
                end

                default: begin
                    arb_state <= ARB_IDLE;
                end
            endcase
        end
    end

endmodule
