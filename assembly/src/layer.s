.include "macros.inc"
fn layer_run
    lit rsi, rdx, ":77\n"
    inv write_all, 1
    sys 34
    done
