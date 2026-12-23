# Changes to cosmic-text 0.19.0

This is [cosmic-text](https://github.com/pop-os/cosmic-text) 0.19.0 as published on crates.io (commit
`c24886c2471e5606587c46090cd25dbbf209186b`), by Jeremy Soller and contributors, under the licences next to this file. Only `src` is
here; the examples, tests, benchmarks and sample fonts are not.

One file differs, `src/font/system.rs`:

- `set_system_font_loader` lets the program supply the list of installed fonts. Without it, every start opens and reads every font file
  on the computer, which takes about a second when they are not in memory yet.
- `FontSystem` remembers which weights each variable font covers. Before, it opened every font file again for each text weight.

Which font is chosen for a piece of text does not change. To see the changes:

    diff <(curl -sL https://static.crates.io/crates/cosmic-text/cosmic-text-0.19.0.crate | tar -xzO cosmic-text-0.19.0/src/font/system.rs) src/font/system.rs
