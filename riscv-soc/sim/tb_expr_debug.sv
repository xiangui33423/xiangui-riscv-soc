module tb_expr_debug;
  localparam int MEM_SIZE=65536;
  logic [7:0] mem [0:MEM_SIZE-1];
  logic [63:0] dmem_araddr;
  function automatic [7:0] rb(input [63:0] a); begin rb=(a<MEM_SIZE)?mem[a[15:0]]:8'h0; end endfunction
  initial begin
    integer i;
    for(i=0;i<MEM_SIZE;i=i+1) mem[i]=0;
    mem['hfff8]=8'h0c;
    dmem_araddr = 64'hfff0;
    #1;
    $display("rb fff8=%02x expr=%02x expr15=%02x addr=%h", rb(64'hfff8), rb(dmem_araddr+8), rb(dmem_araddr+15), dmem_araddr);
    $finish;
  end
endmodule
