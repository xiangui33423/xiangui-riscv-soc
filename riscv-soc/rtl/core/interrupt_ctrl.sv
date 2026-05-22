// ============================================================================
// Interrupt Controller - Simple PLIC
// ============================================================================

module interrupt_ctrl (
    input  logic        clk,
    input  logic        rst_n,
    input  logic        timer_irq,
    input  logic        external_irq,
    input  logic        software_irq,
    output logic        irq_out,
    output logic [1:0]  irq_id
);

    always_comb begin
        if (timer_irq) begin
            irq_out = 1'b1;
            irq_id = 2'b00;
        end else if (software_irq) begin
            irq_out = 1'b1;
            irq_id = 2'b01;
        end else if (external_irq) begin
            irq_out = 1'b1;
            irq_id = 2'b10;
        end else begin
            irq_out = 1'b0;
            irq_id = 2'b11;
        end
    end

endmodule
