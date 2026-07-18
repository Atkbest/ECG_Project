// iobuf_wrapper.v
module iobuf_wrapper (
    input  wire I,    // data to drive onto pin (from IP output)
    input  wire T,    // tristate enable (1=input mode, 0=output mode)
    output wire O,    // data read from pin (to IP input)
    inout  wire IO    // physical bidirectional pin
);
    IOBUF iobuf_inst (
        .I  (I),
        .T  (T),
        .O  (O),
        .IO (IO)
    );
endmodule