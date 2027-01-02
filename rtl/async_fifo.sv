module async_fifo #(
  parameter DSIZE = 32,   // data width
  parameter ASIZE = 4     // address bits -> depth = 2**ASIZE = 16
)(
  // ---- write domain ----
  input  logic             wclk, wrst_n, winc,
  input  logic [DSIZE-1:0] wdata,
  output logic             wfull,
  // ---- read domain ----
  input  logic             rclk, rrst_n, rinc,
  output logic [DSIZE-1:0] rdata,
  output logic             rempty
);

  // ================= MEMORY =================
  logic [DSIZE-1:0] mem [0:(1<<ASIZE)-1];    // 16 x 32
  logic [ASIZE-1:0] waddr, raddr;

  always_ff @(posedge wclk)                  // write port
    if (winc && !wfull) mem[waddr] <= wdata;

  always_ff @(posedge rclk)                  // read port (registered)
    if (rinc && !rempty) rdata <= mem[raddr];

  // ================= WRITE POINTER (write domain) =================
  logic [ASIZE:0] wbin, wgray;               // 5 bits: lap bit + 4 address bits
  logic [ASIZE:0] wbin_next, wgray_next;

  assign wbin_next  = wbin + (winc && !wfull);          // +1 only on an accepted write
  assign wgray_next = wbin_next ^ (wbin_next >> 1);     // binary -> Gray
  assign waddr      = wbin[ASIZE-1:0];                  // lower 4 bits address memory

  always_ff @(posedge wclk or negedge wrst_n)
    if (!wrst_n) {wbin, wgray} <= '0;
    else         {wbin, wgray} <= {wbin_next, wgray_next};

  // ================= READ POINTER (read domain) =================
  logic [ASIZE:0] rbin, rgray;
  logic [ASIZE:0] rbin_next, rgray_next;

  assign rbin_next  = rbin + (rinc && !rempty);         // +1 only on an accepted read
  assign rgray_next = rbin_next ^ (rbin_next >> 1);
  assign raddr      = rbin[ASIZE-1:0];

  always_ff @(posedge rclk or negedge rrst_n)
    if (!rrst_n) {rbin, rgray} <= '0;
    else         {rbin, rgray} <= {rbin_next, rgray_next};

  // ================= SYNCHRONIZERS (2 flops, receiving clock) =================
  logic [ASIZE:0] rq1_wgray, rq2_wgray;      // write pointer -> read domain
  always_ff @(posedge rclk or negedge rrst_n)
    if (!rrst_n) {rq2_wgray, rq1_wgray} <= '0;
    else         {rq2_wgray, rq1_wgray} <= {rq1_wgray, wgray};

  logic [ASIZE:0] wq1_rgray, wq2_rgray;      // read pointer -> write domain
  always_ff @(posedge wclk or negedge wrst_n)
    if (!wrst_n) {wq2_rgray, wq1_rgray} <= '0;
    else         {wq2_rgray, wq1_rgray} <= {wq1_rgray, rgray};

  // ================= FLAGS (registered, compare NEXT pointer) =================
  always_ff @(posedge rclk or negedge rrst_n)              // empty: read domain
    if (!rrst_n) rempty <= 1'b1;
    else         rempty <= (rgray_next == rq2_wgray);

  always_ff @(posedge wclk or negedge wrst_n)              // full: write domain
    if (!wrst_n) wfull <= 1'b0;
    else         wfull <= (wgray_next == {~wq2_rgray[ASIZE:ASIZE-1], wq2_rgray[ASIZE-2:0]});

endmodule
