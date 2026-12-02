## ADDED Requirements

### Requirement: Each entry runs in a fresh sandbox and is judged outside it
The driver SHALL run each (task, arm, repeat) through `claude -p --output-format stream-json --verbose`, keeping
the whole stream as the entry's transcript, in a directory
made from the arm's template for that task alone, with a turn budget and a wall-clock timeout, and
SHALL judge the solution by copying only the arm's one file into a separate fresh directory and
running it against hidden cases the agent was never shown.

#### Scenario: A correct solution
- **WHEN** an entry's solution passes every hidden case within both budgets
- **THEN** its record says `accepted`, with the verdict `pass` and every case passed

#### Scenario: What the agent leaves besides the solution
- **WHEN** the agent leaves a helper file the solution needs
- **THEN** the helper is not carried into the judging directory and the solution fails

#### Scenario: The hidden cases stay hidden
- **WHEN** the prompt and the sandbox are inspected
- **THEN** no hidden input or expected output is in either

### Requirement: Missing data is never zero
A figure Claude Code did not report SHALL be recorded as absent, and an entry whose result carries no
usage SHALL be void rather than accepted or rejected; a total that includes an entry without usage
SHALL be marked a lower bound.

#### Scenario: A result with no usage
- **WHEN** the answer is a success with no usage object
- **THEN** the record is `void` with reason `usage_missing`, its token fields are `null`, and the report counts it as a void

#### Scenario: A run killed at the timeout
- **WHEN** a run passes the wall-clock timeout
- **THEN** its tree is killed, the record is `budget_exceeded` with reason `wall`, its tokens are `null`, and the report marks the totals a lower bound

### Requirement: The driver paces itself to the subscription
The driver SHALL leave a minimum gap between calls, SHALL not start a call while another Claude Code
session in the account looks busy (unless told not to), and on a rate or usage limit SHALL wait until
the reset time the answer gave, without counting the limit answer as an attempt.

#### Scenario: A busy session
- **WHEN** a Claude Code transcript was written within the quiet window
- **THEN** the driver starts nothing, says so, and exits with status 3

#### Scenario: A usage limit with a reset time
- **WHEN** an answer reports a usage limit and a reset time
- **THEN** the driver waits until then, runs the same entry again from a fresh sandbox, and records one invocation

#### Scenario: A wait past the ceiling
- **WHEN** the wait would pass the configured ceiling
- **THEN** the driver stops with status 4 and the same command later resumes

### Requirement: A run resumes where it stopped
The driver SHALL skip every entry that has a line in the journal, and SHALL refuse to resume a run
started with a different task set, model, effort, budget or Claude Code version.

#### Scenario: Resume
- **WHEN** a run stopped after one of three entries and is started again with the same arguments
- **THEN** only the other two entries run

### Requirement: The report names its model and says no more than it measured
The report SHALL name the model that answered and the Claude Code version, SHALL give cost per
accepted solution only beside acceptance, void rate, wall clock and failure modes, SHALL keep the
three cost lines apart, SHALL NOT apply the protocol's decision rule, and SHALL say nothing about any
other vendor's models.

#### Scenario: A trial
- **WHEN** an arm has fewer than thirty entries
- **THEN** the report says it is a trial with no interval and no decision
