## ADDED Requirements

### Requirement: A beginner study states what it did and did not do
A study of how beginners fare with Nazm SHALL say whether any beginner took part, SHALL NOT claim Nazm
was tested on beginners unless one did, and SHALL mark every source it uses as read, abstract-only or
cited second-hand.

#### Scenario: A desk study
- **WHEN** a study uses only published research, public posts and Nazm's own output
- **THEN** its first page says no beginner was recruited, surveyed or contacted, and its limits section says its verdicts are one reader's judgement

#### Scenario: A source that was not opened
- **WHEN** a claim rests on an abstract or on a secondary source
- **THEN** the source is marked as such and the claim is worded no more strongly than that source worded it

### Requirement: Public posts are cited, not harvested
A study SHALL cite a public learner post by link, SHALL quote at most a phrase of it, and SHALL NOT record
the author's name, handle or any account detail, nor contact or reply to the author.

#### Scenario: A learner post
- **WHEN** the study uses a public post
- **THEN** it records a link and what the post shows, with no author identity

### Requirement: A diagnostic is judged by a written rubric
A diagnostic SHALL be judged actionable only by the rubric in `design.md` (locates, names, directs,
does not mislead), and the study SHALL record the output it judged exactly, the binary that produced it, and
the rater.

#### Scenario: A verdict
- **WHEN** a diagnostic is called actionable, partly actionable or not actionable
- **THEN** the study shows its exact text and which of the four questions it met

### Requirement: Findings are proposals
A gap found by the study SHALL be a proposed change listed as a follow-up, and SHALL NOT change a diagnostic,
the guide or the spec in the same change.

#### Scenario: A gap
- **WHEN** the study finds a diagnostic a beginner could not act on
- **THEN** the finding names the proposed change and its evidence, and the change is made, if at all, by its own change and review
