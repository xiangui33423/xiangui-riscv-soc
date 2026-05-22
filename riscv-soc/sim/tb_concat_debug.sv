module tb_concat_debug;
  localparam int MEM_SIZE=65536;
  logic [7:0] mem [0:MEM_SIZE-1];
  logic [63:0] dmem_araddr;
  logic [127:0] dmem_rdata;
  function automatic [7:0] rb(input [63:0] a); begin rb=(a<MEM_SIZE)?mem[a[15:0]]:8'h0; end endfunction
  assign dmem_rdata = {rb(dmem_araddr+15),rb(dmem_araddr+14),rb(dmem_araddr+13),rb(dmem_araddr+12),rb(dmem_araddr+11),rb(dmem_araddr+10),rb(dmem_araddr+9),rb(dmem_araddr+8),rb(dmem_araddr+7),rb(dmem_araddr+6),rb(dmem_araddr+5),rb(dmem_araddr+4),rb(dmem_araddr+3),rb(dmem_araddr+2),rb(dmem_araddr+1),rb(dmem_araddr)};
  initial begin
    integer i;
    for(i=0;i<MEM_SIZE;i=i+1) mem[i]=0;
    mem['hfff8]=8'h0c;
    dmem_araddr = 64'hfff0;
    #1;
    $display("rdata=%h", dmem_rdata);
    $finish;
  end
endmodule
