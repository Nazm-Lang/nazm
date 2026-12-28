//! Semantic context packets over real source, part 3 of 4 (see `common/corpus.rs`). N27.

#![allow(
    clippy::unwrap_used,
    clippy::expect_used,
    clippy::panic,
    clippy::indexing_slicing
)]

mod common;

#[test]
fn every_definition_of_the_repository_has_a_packet_every_layer_agrees_with_part_3_of_4() {
    common::corpus::every_definition_of_the_repository_has_a_packet_every_layer_agrees_with(2);
}
