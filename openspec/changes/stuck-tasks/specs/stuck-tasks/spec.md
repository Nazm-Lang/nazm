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

### Requirement: The other waits of the system hold up no other task
A task that waits for a named pipe or a device opened by path, for a file's lock, for a child's end or for a name to be
looked up SHALL NOT keep another task from running.

#### Scenario: Both ends of a pipe
- **WHEN** two tasks of one worker open the two ends of a named pipe and pass more bytes than it holds
- **THEN** every byte arrives

#### Scenario: A lock held by a task of the same worker
- **WHEN** a task waits for a lock that another holds and lets go of after a sleep
- **THEN** it has the lock then

### Requirement: Pending input is not a deadlock
`N0417` SHALL NOT be reported while a read of standard input is pending, and SHALL be once it has ended and nothing else
can wake a task.

#### Scenario: The input ends
- **WHEN** every task but the reader waits on a channel nobody will use, and the input ends
- **THEN** the program ends with `N0417` and status 2 then, and not before

### Requirement: A stuck group is named
On the task pool, with more than one worker and no supervision, tasks that wait for each other and that nothing else can
wake SHALL be named with `N0420` on standard error, once, where every reference to their channels is accounted for. The
program SHALL go on. A task that could still be woken SHALL NOT be named.

#### Scenario: Two tasks wait for each other while a third runs
- **WHEN** each of two tasks receives from a channel only the other would send on
- **THEN** both are named, with the place of each wait, while the third runs

#### Scenario: A late sender
- **WHEN** a task waits longer than a second for a value another task sends later
- **THEN** nothing is reported

#### Scenario: A channel whose holder is not known
- **WHEN** a waiting task's channel is also held in a message or a struct
- **THEN** nothing is reported
