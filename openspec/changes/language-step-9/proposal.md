# Language, step 9: labels, moving, generic traits, associated types, trait objects

**Why.** The feedback plan's step 9. Each is refused by name today. `audit-n107.md` found none of them a defect; outside
readers asked for them, and the language study (`language-study.md`, 5.3) ranks moving mutable data between tasks second.
Macros stay out: `@derive` and generators cover the need.

**What.** Five additions in five pull requests, each usable alone, in the order of `design.md`. All are in the toolchain
written in Nazm; the seed stays frozen and refuses them. They share semantic epoch 93, since none is released yet.

**Not here.** Supertraits, several bounds on one parameter, generic methods in traits, specialisation, macros.
