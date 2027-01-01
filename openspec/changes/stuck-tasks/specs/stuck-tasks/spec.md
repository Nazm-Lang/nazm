## ADDED Requirements

### Requirement: Waiting for standard input holds up no other task
A task's read of standard input that waits SHALL NOT keep another task from running (`docs/user/spec.md`, *Files and
handles*).

#### Scenario: Silent input
- **WHEN** one task reads standard input that is open and silent, and others pass values to each other
- **THEN** the others finish, with any number of workers

#### Scenario: Shared input
- **WHEN** several tasks read standard input
- **THEN** each byte is given to one of them, and a task that waits its turn uses no processor time

### Requirement: Pending input is not a deadlock
`N0417` SHALL NOT be reported while a read of standard input is pending, and SHALL be once it has ended and nothing else
can wake a task.

#### Scenario: The input ends
- **WHEN** every task but the reader waits on a channel nobody will use, and the input ends
- **THEN** the program ends with `N0417` and status 2 then, and not before
