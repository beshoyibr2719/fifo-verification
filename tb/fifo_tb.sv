interface fifo_if (input bit clk);

  // 1. Signals: one per FIFO port except clk. Match the widths!
  logic        reset;
  logic        wr_en;
  logic [31:0] din;
  logic        full;
  logic        rd_en;
  logic [31:0] dout;
  logic        empty;
  logic [4:0] count;

  // 2. Clocking block: TESTBENCH's view
  //    output = TB drives, input = TB samples
  clocking cb @(posedge clk);
    output wr_en, din, rd_en;
    input full, dout, empty, count;
  endclocking

  // 3. Modports
  modport TEST (clocking cb, output reset);
    modport DUT  (input clk, wr_en, din, rd_en, reset,    // FIFO's inputs (include clk!)
 output full, dout, empty, count );   // FIFO's outputs
  clocking mon_cb @(posedge clk);
    input wr_en, din, rd_en, dout, full, empty, count;   // blank 1: direction?
  endclocking
  modport MON (clocking mon_cb);

endinterface
    
    class FifoTxn;
  // 1. Properties
  static int count = 0;        // shared by ALL FifoTxn objects
  int        id;               // this object's own ID
  rand bit [31:0] data;             // match your FIFO's din width
     // NEW: constraint goes here
  constraint c_corners {
    data dist { 
      32'h0000_0000 := 10,
      32'hFFFF_FFFF := 10,
      [1 : 32'hFFFF_FFFE] :/ 80 };
  }
        rand bit is_write;                       // 1 = write, 0 = read

    int unsigned w_write = 70;      // NOT rand: the generator sets it

  constraint c_op {
    is_write dist { 1 := w_write, 0 := 100 - w_write };   // blank: the read weight, so the two add to 100
  }

  // 2. Constructor: give each new object the next ID
  function new();
    id = count++;               //grab count, then increment it
  endfunction

  // 3. Print method
  function void print();
    $display("FifoTxn id=%0d data=%h", id, data);
  endfunction
endclass
    class Scoreboard;
  bit [31:0] expected[$];      // the queue: a model of what's inside the FIFO
  int match = 0;
  int errors  = 0;

  // Called on every WRITE: remember this value
  function void add(bit [31:0] data);
    expected.push_back(data);           // blank 1: which end do new values go in?
  endfunction

  // Called on every READ: is this the value we expected?
  function void check(bit [31:0] actual);
    bit [31:0] exp;
    exp = expected.pop_front();         // blank 2: which end does the oldest value come out of?

    if ( exp == actual )                // blank 3: what two things are you comparing?
      match++;
    else begin
      errors++;
      $display("ERROR: expected %h, got %h", exp, actual);   // blank 4: same two, in order
    end
  endfunction
    // Called every edge: does the DUT's full/empty match the model?
  function void check_flags(bit dut_full, bit dut_empty);
    bit exp_full, exp_empty;
    exp_full  = (expected.size() == 16);
    exp_empty = (expected.size() == 0);

    if (dut_full != exp_full) begin          // "doesn't match"
      errors++;
      $display("FLAG ERROR: full=%0b, model has %0d entries", dut_full, expected.size());
    end
    if (dut_empty != exp_empty) begin        // blank 2: same operator
      errors++;
      $display("FLAG ERROR: empty=%0b, model has %0d entries", dut_empty, expected.size());
    end
  endfunction
endclass

class Monitor;
  virtual fifo_if.MON vif;   // watch only view
  Scoreboard sb;             // who it reports to

  function new(virtual fifo_if.MON vif, Scoreboard sb);
    this.vif = vif;
    this.sb  = sb;
  endfunction

  task run();
    bit pending_read = 0;            // "a read was accepted on the last edge"
    forever begin
      @(vif.mon_cb);
      if (pending_read)
        sb.check(vif.mon_cb.dout);
      sb.check_flags(vif.mon_cb.full, vif.mon_cb.empty);                                   
      if (vif.mon_cb.wr_en && !vif.mon_cb.full)                                 //write accepted?
        sb.add(vif.mon_cb.din);
      pending_read = vif.mon_cb.rd_en && !vif.mon_cb.empty;                      //read accepted?
    end
  endtask
endclass

    class Driver;
  virtual fifo_if.TEST vif;
  Scoreboard sb;

      function new(virtual fifo_if.TEST vif, Scoreboard sb);
    this.vif = vif;                  // 'this' from Ch. 5: property = argument
    this.sb = sb;
  endfunction

  // Write one transaction into the FIFO
  task send(FifoTxn t);
    vif.cb.wr_en <= 1;
    vif.cb.din   <= t.data;        // where does the data live now?
    @(vif.cb);
    vif.cb.wr_en <= 0;
  endtask

  // Read one value back and print it (same timing as Monday's read)
  task read();
    vif.cb.rd_en <= 1;
    @(vif.cb);                          // the edge where the FIFO decides
    vif.cb.rd_en <= 0;
    @(vif.cb);                          // dout is now valid
  endtask
endclass
    class Generator;
  Driver drv;

  function new(Driver drv);
    this.drv = drv;
  endfunction

    task run(int n);
    FifoTxn t;
    int phase_w = 80;                // start in a FILL phase
    for (int i = 0; i < n; i++) begin      // ← the ONLY loop
      if (i % 30 == 0 && i != 0)
        phase_w = 100 - phase_w;   // blank: flip 80 ↔ 20
      t = new();                   // new object every iteration
      t.w_write = phase_w;         // set the odds…
      if (!t.randomize())          // …THEN randomize
        $fatal(1, "randomize failed");
      t.print();
      if (t.is_write)
        drv.send(t);
      else
        drv.read();
    end                                        // ← closes the for loop
  endtask
endclass
    program automatic test(fifo_if f);
  initial begin
    Scoreboard sb;              // handle to a Scoreboard
    Driver    drv;              // handle to a Driver (null for now)
    Generator gen;              // handle to a Generator (null for now)
    Monitor mon;

    // 1. Build the testbench objects
    sb = new();
    drv = new(f,sb);             // the driver needs the interface. What's it called in this program?
    gen = new(drv);             // the generator needs the driver
    mon = new(f, sb);

    // 2. Reset (same as Monday)
    f.reset    <= 1;
    f.cb.wr_en <= 0;
    f.cb.rd_en <= 0;
    repeat (2) @(f.cb);
    f.reset <= 0;
    @(f.cb);

    fork
      mon.run();                                   //start the monitor
    join_none


    // 3. Run the test
    	gen.run(300);
    repeat (16) drv.read();   // how many reads guarantee the FIFO is empty, no matter what?
    $display("RESULT: %0d match, %0d errors", sb.match, sb.errors);
    $display("LEFTOVER in scoreboard: %0d", sb.expected.size());   // what queue method gives the count?
  end
endprogram
    
    module top;
  bit clk;
  always #5 clk = ~clk;          // 10ns period, first posedge at 5ns (no edge at time 0)

  fifo_if f(clk);                // the interface instance, named f

  fifo_buffer dut (
    .clk   (clk),
    .reset (f.reset),
    .wr_en (f.wr_en),
    .din   (f.din),
    .full  (f.full),
    .rd_en (f.rd_en),
    .dout  (f.dout),
    .empty (f.empty),
    .count (f.count)
  );

  test t1(f);                    // the testbench, connected through the interface

  initial begin
    $dumpfile("dump.vcd");
    $dumpvars(0, top);           // for waveforms in EPWave
    
  end
endmodule
