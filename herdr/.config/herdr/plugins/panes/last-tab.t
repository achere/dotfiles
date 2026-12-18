#!/usr/bin/perl
# Checks prefix+tab's pure layer in Panes.pm: which tab, in any space,
# last_tab picks from a snapshot's panes and the focus records. No herdr server involved.
# Run: perl last-tab.t
use strict;
use warnings;
use FindBin;
use lib $FindBin::Bin;
use Test::More;
use Panes;

sub p { +{ pane_id => $_[0], tab_id => $_[1], workspace_id => $_[2] // 'w1' } }

# Tabs t1 and t2 hold one pane each, t3 two; t9 is another space's.
my @panes = (p('a', 't1'), p('b', 't2'), p('c', 't3'), p('d', 't3'), p('z', 't9', 'w2'));

is last_tab(\@panes, 'a', { a => 3, b => 2, c => 1 }), 't2', 'the tab left last: the newest record outside this tab';
is last_tab(\@panes, 'b', { a => 3, b => 4, c => 1 }), 't1', 'toggling: from the tab just reached, back to the one left';
is last_tab(\@panes, 'a', { a => 9, c => 1, d => 2 }), 't3', 'any pane of a tab counts, the newest wins';
is last_tab(\@panes, 'c', { c => 9, d => 8, a => 1 }), 't1', 'a pane of this tab never counts, whatever its record';
is last_tab(\@panes, 'a', { a => 3, b => 2, z => 9 }), 't9', 'a tab in another space counts: the last position is space and tab';
is last_tab(\@panes, 'z', { z => 9, a => 3, b => 2 }), 't1', '... and from there the way back crosses spaces too';
is last_tab(\@panes, 'a', { a => 3 }), undef, 'no record outside this tab: nowhere to go';
is last_tab(\@panes, 'a', {}), undef, 'no records at all';
is last_tab([p('a', 't1')], 'a', { a => 1 }), undef, 'a single tab';
is last_tab(\@panes, 'gone', { a => 1 }), undef, 'a focused pane the snapshot lacks';
is last_tab([grep { $_->{pane_id} ne 'b' } @panes], 'a', { a => 3, b => 2, c => 1 }), 't3', 'a record of a closed pane is ignored';

done_testing;
