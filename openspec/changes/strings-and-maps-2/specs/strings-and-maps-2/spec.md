## ADDED Requirements

### Requirement: A map's order is unchanged
The slot a key takes, the table's size and when it grows SHALL be what they were before this
change, so every map iterates its keys and values in the same order.

#### Scenario: A map of inserts, removals and growth
- **WHEN** a program inserts 3,000 keys with `m[k] += v`, removes a third, sets 500 more and prints
  `hashmap_keys`, `hashmap_values` and `top`
- **THEN** its output is the same as `main`'s build of it

### Requirement: The byte scan keeps the loop's checks
A loop the byte scan replaces SHALL end with the same index, and SHALL stop the program at the
same index, with the same message, position and status, as the loop it replaces.

#### Scenario: A start below zero and an end past the string
- **WHEN** the idiom runs from -1, and up to an end past the string with no match before it
- **THEN** the program fails with `N0405` at the `str_byte` call, naming the index the loop would
  have read first outside the string
