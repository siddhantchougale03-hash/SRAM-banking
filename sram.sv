module ssr_bank(clk,addr,wdata,rdata,cs,we); //the code for 1 ssram bank memory
  parameter DATA_WIDTH =32;//each ssram memory has 32 bits as the data storing
  parameter DEPTH= 256; // each memory bank consists of 256 word processing capability
  localparam addr_width = $clog2(DEPTH) ;
  input logic clk;
 input logic [7:0] addr;
  input logic [31:0] wdata; 
output logic [31:0] rdata;
  input logic cs,we;
  logic [DATA_WIDTH-1:0] mem [0:DEPTH-1];
  
  always_ff @(posedge clk) //an synchrounous behaviour block
    begin  
      if(cs==1) begin
        if(cs && we) begin
          (mem[addr]) <= wdata;
          end else if (cs && !we)
            rdata <= (mem[addr]);
        end
     
    end
      endmodule
      
module rra(clk,rst_n,req,grant); //a 4 input round robin arbitor 
  input logic clk;
  input logic rst_n;// an active low reset initially it priority to the master0
  input logic [3:0] req;// whenever the master is 1 the request is sent fromthe master to the arbitor
  output logic [3:0] grant; //uses one hot signalling which tells that the winning master has to access the ssram
  logic [1:0] ptr, next_ptr;
  logic [1:0] idx0, idx1, idx2, idx3;//the pointers which traverse through the master
  always_ff @(posedge clk or negedge rst_n)
    begin
      if(!rst_n) begin
        ptr<=2'b00;
      end else begin
       ptr<= next_ptr;
      end
    end
  
 
 always @(*) begin
    // 1. Default values (prevents latches and blocks grants during reset)
    grant = 4'b0000;
    next_ptr = ptr;

    // 2. Calculate candidate indices in rotating priority order
    // (2-bit addition wraps around modulo 4 automatically: e.g., 3 + 1 = 0)
    idx0 = ptr; // 1st priority
    idx1 = ptr + 2'd1; // 2nd priority
    idx2 = ptr + 2'd2; // 3rd priority
    idx3 = ptr + 2'd3; // 4th priority

    // 3. Evaluate active requests only when reset is released (rst_n == 1)
    if (rst_n) begin
      if (req[idx0]) begin
        grant[idx0] = 1'b1;
        next_ptr = idx0 + 2'd1;
      end else if (req[idx1]) begin
        grant[idx1] = 1'b1;
        next_ptr = idx1 + 2'd1;
      end else if (req[idx2]) begin
        grant[idx2] = 1'b1;
        next_ptr = idx2 + 2'd1;
      end else if (req[idx3]) begin
        grant[idx3] = 1'b1;
        next_ptr = idx3 + 2'd1;
      end
    end
  end

endmodule
      
      
module decoder_2_to_4(
  input logic req, //just likethe enable pin in the decoder
  input logic [1:0] bank_sel, //selects which bank to select based on the lower bits which are one hot
  output logic [3:0] bank_req); //one hot output vector going to the 4 bank arbitors
  always_comb begin 
    bank_req=4'b0000;//to prevent latch condition
 
    if(req==1)
       begin
         unique case(bank_sel)
           2'b00: bank_req=4'b0001;
           2'b01: bank_req=4'b0010;
           2'b10: bank_req=4'b0100;
           2'b11: bank_req=4'b1000;
           default: bank_req=4'b0000;
         endcase
       end
  end
endmodule  

module mux_4_to_1 #(
  parameter int WIDTH=32)
  (input logic [WIDTH-1:0] in0,in1,in2,in3,
  input logic [3:0] sel,
  output logic [WIDTH-1:0] out);
  always_comb
    begin
      out='0;
      
        unique case(sel)
          4'b0001 : out=in0;
         4'b0010 : out=in1;
         4'b0100 : out=in2;
         4'b1000 : out=in3;
          default:out='0;
        endcase
      end
endmodule
        

module ssram_top(
    input logic clk,     
    input logic rst_n,
    input logic [3:0] m_req,
    input logic [3:0][9:0] m_addr,   
    input logic [3:0] m_we,
    input logic [3:0][31:0] m_wdata,

    output logic [3:0][31:0] m_rdata,
    output logic [3:0] m_grant,
    output logic [3:0] m_rvalid
);
      
    logic [3:0][3:0] dec_out;

   // 4 decoders (one for each master)
    genvar m;
    generate
        for (m = 0; m < 4; m++) begin : gen_decoders
            decoder_2_to_4 u_dec (
                .req (m_req[m]),
                .bank_sel (m_addr[m][1:0]), // Bottom 2 bits select the bank (0 to 3)
                .bank_req (dec_out[m]) // 4-bit one-hot output
            );
        end
    endgenerate
                    // -------------------------------------------------------------------------
    // Step 3: Route Decoded Requests to Bank Arbiters
    // -------------------------------------------------------------------------
    logic [3:0] ar0, ar1, ar2, ar3; // 4-bit request buses for Banks 0, 1, 2, 3
    logic [3:0] gr0, gr1, gr2, gr3; // 4-bit one-hot grant buses from Banks 0, 1, 2, 3

    // Transpose matrix: gather each master's request bit for each specific bank
    // Bit [3] = Master 3, Bit [2] = Master 2, Bit [1] = Master 1, Bit [0] = Master 0
    assign ar0 = {dec_out[3][0], dec_out[2][0], dec_out[1][0], dec_out[0][0]}; // Bank 0
    assign ar1 = {dec_out[3][1], dec_out[2][1], dec_out[1][1], dec_out[0][1]}; // Bank 1
    assign ar2 = {dec_out[3][2], dec_out[2][2], dec_out[1][2], dec_out[0][2]}; // Bank 2
    assign ar3 = {dec_out[3][3], dec_out[2][3], dec_out[1][3], dec_out[0][3]}; // Bank 3

    // Instantiate 4 Round-Robin Arbiters (one per SRAM bank)
    rra u_rra_bank0 (
        .clk (clk),
        .rst_n (rst_n),
        .req (ar0),
        .grant (gr0)
    );

    rra u_rra_bank1 (
        .clk (clk),
        .rst_n (rst_n),
        .req (ar1),
        .grant (gr1)
    );

    rra u_rra_bank2 (
        .clk (clk),
        .rst_n (rst_n),
        .req (ar2),
        .grant (gr2)
    );

    rra u_rra_bank3 (
        .clk (clk),
        .rst_n (rst_n),
        .req (ar3),
        .grant (gr3)
    );
    // -------------------------------------------------------------------------
        // -------------------------------------------------------------------------
    // Steps 4, 5, and 6: Bank Muxes, SRAM Banks, Grants & Read Return Path
    // -------------------------------------------------------------------------

    // Internal Bank Signals
    logic bank0_cs, bank1_cs, bank2_cs, bank3_cs;
    logic bank0_we, bank1_we, bank2_we, bank3_we;
    logic [7:0] bank0_addr, bank1_addr, bank2_addr, bank3_addr;
    logic [31:0] bank0_wdata, bank1_wdata, bank2_wdata, bank3_wdata;
    logic [31:0] bank0_rdata, bank1_rdata, bank2_rdata, bank3_rdata;

    // Delayed grant registers (1-cycle pipeline for synchronous read data)
    logic [3:0] gr0_q, gr1_q, gr2_q, gr3_q;

    // -------------------------------------------------------------------------
    // Step 4: Chip Selects, Input Muxes & 4 Synchronous SRAM Banks
    // -------------------------------------------------------------------------
    assign bank0_cs = |gr0;
    assign bank1_cs = |gr1;
    assign bank2_cs = |gr2;
    assign bank3_cs = |gr3;

    // --- BANK 0 ---
    mux_4_to_1 #(.WIDTH(1)) u_b0_we (.in0(m_if[0].we), .in1(m_if[1].we), .in2(m_if[2].we), .in3(m_if[3].we), .sel(gr0), .out(bank0_we));
    mux_4_to_1 #(.WIDTH(8)) u_b0_addr (.in0(m_if[0].addr[9:2]),.in1(m_if[1].addr[9:2]),.in2(m_if[2].addr[9:2]),.in3(m_if[3].addr[9:2]),.sel(gr0), .out(bank0_addr));
    mux_4_to_1 #(.WIDTH(32)) u_b0_wdata (.in0(m_if[0].wdata), .in1(m_if[1].wdata), .in2(m_if[2].wdata), .in3(m_if[3].wdata), .sel(gr0), .out(bank0_wdata));
    ssr_bank u_bank0 (.clk(clk), .addr(bank0_addr), .wdata(bank0_wdata), .rdata(bank0_rdata), .cs(bank0_cs), .we(bank0_we));

    // --- BANK 1 ---
    mux_4_to_1 #(.WIDTH(1)) u_b1_we (.in0(m_if[0].we), .in1(m_if[1].we), .in2(m_if[2].we), .in3(m_if[3].we), .sel(gr1), .out(bank1_we));
    mux_4_to_1 #(.WIDTH(8)) u_b1_addr (.in0(m_if[0].addr[9:2]),.in1(m_if[1].addr[9:2]),.in2(m_if[2].addr[9:2]),.in3(m_if[3].addr[9:2]),.sel(gr1), .out(bank1_addr));
    mux_4_to_1 #(.WIDTH(32)) u_b1_wdata (.in0(m_if[0].wdata), .in1(m_if[1].wdata), .in2(m_if[2].wdata), .in3(m_if[3].wdata), .sel(gr1), .out(bank1_wdata));
    ssr_bank u_bank1 (.clk(clk), .addr(bank1_addr), .wdata(bank1_wdata), .rdata(bank1_rdata), .cs(bank1_cs), .we(bank1_we));

    // --- BANK 2 ---
    mux_4_to_1 #(.WIDTH(1)) u_b2_we (.in0(m_if[0].we), .in1(m_if[1].we), .in2(m_if[2].we), .in3(m_if[3].we), .sel(gr2), .out(bank2_we));
    mux_4_to_1 #(.WIDTH(8)) u_b2_addr (.in0(m_if[0].addr[9:2]),.in1(m_if[1].addr[9:2]),.in2(m_if[2].addr[9:2]),.in3(m_if[3].addr[9:2]),.sel(gr2), .out(bank2_addr));
    mux_4_to_1 #(.WIDTH(32)) u_b2_wdata (.in0(m_if[0].wdata), .in1(m_if[1].wdata), .in2(m_if[2].wdata), .in3(m_if[3].wdata), .sel(gr2), .out(bank2_wdata));
    ssr_bank u_bank2 (.clk(clk), .addr(bank2_addr), .wdata(bank2_wdata), .rdata(bank2_rdata), .cs(bank2_cs), .we(bank2_we));

    // --- BANK 3 ---
    mux_4_to_1 #(.WIDTH(1)) u_b3_we (.in0(m_if[0].we), .in1(m_if[1].we), .in2(m_if[2].we), .in3(m_if[3].we), .sel(gr3), .out(bank3_we));
    mux_4_to_1 #(.WIDTH(8)) u_b3_addr (.in0(m_if[0].addr[9:2]),.in1(m_if[1].addr[9:2]),.in2(m_if[2].addr[9:2]),.in3(m_if[3].addr[9:2]),.sel(gr3), .out(bank3_addr));
    mux_4_to_1 #(.WIDTH(32)) u_b3_wdata (.in0(m_if[0].wdata), .in1(m_if[1].wdata), .in2(m_if[2].wdata), .in3(m_if[3].wdata), .sel(gr3), .out(bank3_wdata));
    ssr_bank u_bank3 (.clk(clk), .addr(bank3_addr), .wdata(bank3_wdata), .rdata(bank3_rdata), .cs(bank3_cs), .we(bank3_we));

    // -------------------------------------------------------------------------
    // Step 5: Master Grant Signals (Combinational, Same Clock Cycle)
    // -------------------------------------------------------------------------
    assign m_if[0].grant = gr0[0] | gr1[0] | gr2[0] | gr3[0];
    assign m_if[1].grant = gr0[1] | gr1[1] | gr2[1] | gr3[1];
    assign m_if[2].grant = gr0[2] | gr1[2] | gr2[2] | gr3[2];
    assign m_if[3].grant = gr0[3] | gr1[3] | gr2[3] | gr3[3];

    // -------------------------------------------------------------------------
    // Step 6: 1-Cycle Pipeline Alignment & Read Data Return Muxes
    // -------------------------------------------------------------------------
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            gr0_q <= 4'b0000;
            gr1_q <= 4'b0000;
            gr2_q <= 4'b0000;
            gr3_q <= 4'b0000;
            m_if[0].rvalid <= 1'b0;
            m_if[1].rvalid <= 1'b0;
            m_if[2].rvalid <= 1'b0;
            m_if[3].rvalid <= 1'b0;
        end else begin
            // Delay grants by 1 cycle to match ssr_bank read latency
            gr0_q <= gr0;
            gr1_q <= gr1;
            gr2_q <= gr2;
            gr3_q <= gr3;

            // Read data is valid next cycle only if master won access AND it was a read (!we)
            m_if[0].rvalid <= m_if[0].grant && !m_if[0].we;
            m_if[1].rvalid <= m_if[1].grant && !m_if[1].we;
            m_if[2].rvalid <= m_if[2].grant && !m_if[2].we;
            m_if[3].rvalid <= m_if[3].grant && !m_if[3].we;
        end
    end

    // Return Muxes: Route winning bank's rdata back to each master
    mux_4_to_1 #(.WIDTH(32)) u_m0_rdata (
        .in0(bank0_rdata), .in1(bank1_rdata), .in2(bank2_rdata), .in3(bank3_rdata),
        .sel({gr3_q[0], gr2_q[0], gr1_q[0], gr0_q[0]}),
        .out(m_if[0].rdata)
    );

    mux_4_to_1 #(.WIDTH(32)) u_m1_rdata (
        .in0(bank0_rdata), .in1(bank1_rdata), .in2(bank2_rdata), .in3(bank3_rdata),
        .sel({gr3_q[1], gr2_q[1], gr1_q[1], gr0_q[1]}),
        .out(m_if[1].rdata)
    );

    mux_4_to_1 #(.WIDTH(32)) u_m2_rdata (
        .in0(bank0_rdata), .in1(bank1_rdata), .in2(bank2_rdata), .in3(bank3_rdata),
        .sel({gr3_q[2], gr2_q[2], gr1_q[2], gr0_q[2]}),
        .out(m_if[2].rdata)
    );

    mux_4_to_1 #(.WIDTH(32)) u_m3_rdata (
        .in0(bank0_rdata), .in1(bank1_rdata), .in2(bank2_rdata), .in3(bank3_rdata),
        .sel({gr3_q[3], gr2_q[3], gr1_q[3], gr0_q[3]}),
        .out(m_if[3].rdata)
    );

endmodule
