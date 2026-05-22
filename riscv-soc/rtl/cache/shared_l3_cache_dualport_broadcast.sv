module shared_l3_cache_dualport_broadcast #(
    parameter int CACHE_SIZE = 131072,
    parameter int WAYS       = 8,
    parameter int LINE_SIZE  = 16,
    parameter logic [63:0] INV_BASE = 64'h0,
    parameter logic [63:0] INV_SIZE = 64'h0400_0000,
    parameter logic [63:0] CPU_ADDR_BASE = 64'h0000_0000_8000_0000
) (
    input  logic         clk,
    input  logic         rst_n,

    input  logic [63:0]  a_araddr,
    input  logic         a_arvalid,
    output logic         a_arready,
    output logic [127:0] a_rdata,
    output logic         a_rvalid,
    input  logic         a_rready,
    input  logic [63:0]  a_awaddr,
    input  logic         a_awvalid,
    output logic         a_awready,
    input  logic [127:0] a_wdata,
    input  logic [15:0]  a_wstrb,
    input  logic         a_wvalid,
    output logic         a_wready,
    output logic         a_bvalid,
    input  logic         a_bready,

    input  logic [63:0]  b_araddr,
    input  logic         b_arvalid,
    output logic         b_arready,
    output logic [127:0] b_rdata,
    output logic         b_rvalid,
    input  logic         b_rready,
    input  logic [63:0]  b_awaddr,
    input  logic         b_awvalid,
    output logic         b_awready,
    input  logic [127:0] b_wdata,
    input  logic [15:0]  b_wstrb,
    input  logic         b_wvalid,
    output logic         b_wready,
    output logic         b_bvalid,
    input  logic         b_bready,

    output logic         a_inv_valid,
    output logic [63:0]  a_inv_addr,
    input  logic         a_inv_ready,
    output logic         b_inv_valid,
    output logic [63:0]  b_inv_addr,
    input  logic         b_inv_ready,

    output logic [63:0]  mem_araddr,
    output logic         mem_arvalid,
    input  logic         mem_arready,
    input  logic [127:0] mem_rdata,
    input  logic         mem_rvalid,
    output logic         mem_rready,
    output logic [63:0]  mem_awaddr,
    output logic         mem_awvalid,
    input  logic         mem_awready,
    output logic [127:0] mem_wdata,
    output logic [15:0]  mem_wstrb,
    output logic         mem_wvalid,
    input  logic         mem_wready,
    input  logic         mem_bvalid,
    output logic         mem_bready
);

    typedef enum logic [2:0] {
        ARB_IDLE,
        ARB_BUSY_A,
        ARB_BUSY_B,
        ARB_INV_A,
        ARB_INV_B
    } arb_state_e;

    arb_state_e arb_state;
    logic       active_is_write;
    logic       rr_turn;
    logic [63:0] pending_inv_addr;

    logic       a_req;
    logic       b_req;
    logic       select_a_idle;
    logic       select_b_idle;
    logic       select_a_need_inv;
    logic       select_b_need_inv;
    logic       active_a_now;
    logic       active_b_now;
    logic       current_is_write;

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

    assign a_req = a_awvalid || a_arvalid;
    assign b_req = b_awvalid || b_arvalid;

    assign select_a_idle = (arb_state == ARB_IDLE) && a_req && (!b_req || !rr_turn);
    assign select_b_idle = (arb_state == ARB_IDLE) && b_req && (!a_req || rr_turn);
    assign select_a_need_inv = select_a_idle && a_awvalid && is_inv_addr(a_awaddr);
    assign select_b_need_inv = select_b_idle && b_awvalid && is_inv_addr(b_awaddr);

    assign active_a_now = (arb_state == ARB_BUSY_A) || (select_a_idle && !select_a_need_inv);
    assign active_b_now = (arb_state == ARB_BUSY_B) || (select_b_idle && !select_b_need_inv);

    assign current_is_write = (arb_state == ARB_BUSY_A || arb_state == ARB_BUSY_B)
                              ? active_is_write
                              : (select_a_idle ? a_awvalid :
                                 (select_b_idle ? b_awvalid : 1'b0));

    assign l3_cpu_araddr  = active_a_now ? a_araddr : b_araddr;
    assign l3_cpu_arvalid = active_a_now ? ((!current_is_write) && a_arvalid)
                                         : (active_b_now ? ((!current_is_write) && b_arvalid) : 1'b0);
    assign l3_cpu_rready  = active_a_now ? a_rready
                                         : (active_b_now ? b_rready : 1'b0);

    assign l3_cpu_awaddr  = active_a_now ? a_awaddr : b_awaddr;
    assign l3_cpu_awvalid = active_a_now ? (current_is_write && a_awvalid)
                                         : (active_b_now ? (current_is_write && b_awvalid) : 1'b0);
    assign l3_cpu_wdata   = active_a_now ? a_wdata : b_wdata;
    assign l3_cpu_wstrb   = active_a_now ? a_wstrb : b_wstrb;
    assign l3_cpu_wvalid  = active_a_now ? (current_is_write && a_wvalid)
                                         : (active_b_now ? (current_is_write && b_wvalid) : 1'b0);
    assign l3_cpu_bready  = active_a_now ? a_bready
                                         : (active_b_now ? b_bready : 1'b0);

    assign a_arready = active_a_now && !current_is_write && l3_cpu_arready;
    assign a_awready = active_a_now &&  current_is_write && l3_cpu_awready;
    assign a_wready  = active_a_now &&  current_is_write && l3_cpu_wready;
    assign b_arready = active_b_now && !current_is_write && l3_cpu_arready;
    assign b_awready = active_b_now &&  current_is_write && l3_cpu_awready;
    assign b_wready  = active_b_now &&  current_is_write && l3_cpu_wready;

    assign a_rdata  = l3_cpu_rdata;
    assign b_rdata  = l3_cpu_rdata;
    assign a_rvalid = (arb_state == ARB_BUSY_A) && !active_is_write && l3_cpu_rvalid;
    assign b_rvalid = (arb_state == ARB_BUSY_B) && !active_is_write && l3_cpu_rvalid;
    assign a_bvalid = (arb_state == ARB_BUSY_A) &&  active_is_write && l3_cpu_bvalid;
    assign b_bvalid = (arb_state == ARB_BUSY_B) &&  active_is_write && l3_cpu_bvalid;

    assign a_inv_valid = (arb_state == ARB_INV_A);
    assign b_inv_valid = (arb_state == ARB_INV_B);
    assign a_inv_addr  = pending_inv_addr;
    assign b_inv_addr  = pending_inv_addr;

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
            active_is_write  <= 1'b0;
            pending_inv_addr <= '0;
            rr_turn          <= 1'b0;
        end else begin
            case (arb_state)
                ARB_IDLE: begin
                    if (select_a_idle) begin
                        active_is_write  <= a_awvalid;
                        pending_inv_addr <= CPU_ADDR_BASE + {a_awaddr[63:4], 4'b0};
                        if (select_a_need_inv)
                            arb_state <= ARB_INV_B;
                        else
                            arb_state <= ARB_BUSY_A;
                    end else if (select_b_idle) begin
                        active_is_write  <= b_awvalid;
                        pending_inv_addr <= CPU_ADDR_BASE + {b_awaddr[63:4], 4'b0};
                        if (select_b_need_inv)
                            arb_state <= ARB_INV_A;
                        else
                            arb_state <= ARB_BUSY_B;
                    end
                end

                ARB_BUSY_A: begin
                    if (!active_is_write) begin
                        if (l3_cpu_rvalid && a_rready) begin
                            arb_state <= ARB_IDLE;
                            rr_turn   <= 1'b1;
                        end
                    end else begin
                        if (l3_cpu_bvalid && a_bready) begin
                            arb_state <= ARB_IDLE;
                            rr_turn   <= 1'b1;
                        end
                    end
                end

                ARB_BUSY_B: begin
                    if (!active_is_write) begin
                        if (l3_cpu_rvalid && b_rready) begin
                            arb_state <= ARB_IDLE;
                            rr_turn   <= 1'b0;
                        end
                    end else begin
                        if (l3_cpu_bvalid && b_bready) begin
                            arb_state <= ARB_IDLE;
                            rr_turn   <= 1'b0;
                        end
                    end
                end

                ARB_INV_A: begin
                    if (a_inv_ready)
                        arb_state <= ARB_BUSY_B;
                end

                ARB_INV_B: begin
                    if (b_inv_ready)
                        arb_state <= ARB_BUSY_A;
                end

                default: arb_state <= ARB_IDLE;
            endcase
        end
    end

endmodule
