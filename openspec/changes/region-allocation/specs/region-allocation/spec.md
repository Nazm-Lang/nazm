## ADDED Requirements

### Requirement: Behaviour is unchanged
For every program in the self-build's corpus, output, failures, exit status and the memory report
(`NAZM_MEMORY_REPORT=1`) SHALL equal those of the seed's build with each of borrowed reads, regions,
the niche layout and reuse turned on. This SHALL hold with and without a heap limit and on every
backend. No program SHALL need an annotation, and no new diagnostic or `unsafe` SHALL appear.

#### Scenario: binary-trees with every slice on
- **WHEN** `bench/compare/nazm/bintrees.nz` is built with and without `--heap-limit 256M` and run
  at depth 10 with the memory report
- **THEN** its output, status and report equal the seed's build of the same program

### Requirement: A borrowed read never outlives what it borrows
A payload read or `box_get` SHALL become a borrow only when its root (a parameter, or an owning
local) is not dropped, moved or written while the borrow is live, and only when every use of the
borrow is a borrow use. The validator SHALL reject any MIR in which this fails.

#### Scenario: A borrow returned
- **WHEN** the mutant that returns a borrowed local is applied
- **THEN** `pipeline mutants` reports it caught by the validator

### Requirement: A region is freed only when nothing can reach it
A box SHALL be allocated in a region only for a value of a region-closed type made by a producer.
That value SHALL be used only as a borrow, by callees whose result and other parameter types cannot
hold its box types. The region SHALL be freed exactly once on every path, normal and failure,
at a point after which no local derived from the value is live. The validator SHALL re-check
every region independently of the analysis.

#### Scenario: A tree that escapes gets no region
- **WHEN** a program returns, stores in a `Vec`, captures, or passes to a function returning
  `Box[Tree]` a tree made by a producer
- **THEN** `pipeline regions` lists that site as refused with its reason, and the program runs as
  the seed's build does

#### Scenario: A use after the region's free
- **WHEN** the mutant that moves `region_free` before a later use of a derived local is applied
- **THEN** the validator rejects it

#### Scenario: A failure while a region is live
- **WHEN** a producer fails half-way through building a tree in a region
- **THEN** the failure is reported as before, the region is freed on the failure path, and the
  memory report equals the seed's build

### Requirement: A region never crosses a task or reaches C
No region-derived value SHALL be a `spawn` argument, a capture, a channel's value or a foreign
argument. A region's header SHALL live in its function's frame, and no thread-local address SHALL
be held across a preemption point.

#### Scenario: A region value passed to a task
- **WHEN** the mutant that passes a region-derived local to a `Spawn` is applied
- **THEN** the validator rejects it, independently of the checker's `N0321`

### Requirement: The heap limit holds
Under a heap limit, every byte of every region chunk SHALL be reserved through the counted heap
before it is used. An allocation past the limit SHALL stop the program with `N0406` and status 2.

#### Scenario: Regions past the limit
- **WHEN** a program built with `--heap-limit 256M` builds region trees without bound
- **THEN** it stops with `error[N0406]` naming the limit, status 2, and its peak resident memory
  stays within host-run's ceiling

### Requirement: The runtime revision says so
Each slice that changes the contract between generated code and the runtime SHALL bump the
toolchain's runtime ABI revision (`rb_abi_revision`), with its history line and its
`docs/user/stability.md` row. A program with no consumer site SHALL keep its runtime units byte
for byte.

#### Scenario: A program with no box
- **WHEN** a program without a box is built before and after R1
- **THEN** its LIR and runtime units are identical apart from the revision in its object keys
