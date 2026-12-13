#!/usr/bin/perl
# Checks move-tab.pl's pure layer: the pane moves that rebuild a tab's
# splits in another space, the menu, the key that picks a space, and where
# the first pane goes. No herdr server involved. Run: perl move-tab.t
use strict;
use warnings;
use FindBin;
use Test::More;

require "$FindBin::Bin/move-tab.pl";

# layout.export's tree (herdr 0.9.5): a split's ratio is its first child's share.
sub leaf { +{ type => 'pane', pane_id => $_[0] } }
sub sp   { my ($dir, $ratio, $first, $second) = @_;
           +{ type => 'split', direction => $dir, ratio => $ratio, first => $first, second => $second } }
sub mv   { my ($pane, $target, $split, $ratio) = @_;
           +{ pane => $pane, target => $target, split => $split, ratio => $ratio } }

is_deeply [rebuild_moves(leaf('p1'))], ['p1'], 'one pane: it opens the tab, nothing to split';

is_deeply [rebuild_moves(sp('right', 0.7, leaf('p1'), leaf('p2')))],
  ['p1', mv('p2', 'p1', 'right', 0.7)],
  'two panes: the second splits the first at the same ratio';

# 1 on the left, 2 over 3 on the right.
is_deeply [rebuild_moves(sp('right', 0.7, leaf('p1'), sp('down', 0.25, leaf('p2'), leaf('p3'))))],
  ['p1', mv('p2', 'p1', 'right', 0.7), mv('p3', 'p2', 'down', 0.25)],
  'a split column: its top pane lands first, then the one below it';

# Two columns, each split: a over b | c over d.
is_deeply [rebuild_moves(sp('right', 0.53, sp('down', 0.85, leaf('a'), leaf('b')), sp('down', 0.5, leaf('c'), leaf('d'))))],
  ['a', mv('c', 'a', 'right', 0.53), mv('b', 'a', 'down', 0.85), mv('d', 'c', 'down', 0.5)],
  'the outer split first, so each pane splits only its own region';

# a | b over c.
is_deeply [rebuild_moves(sp('down', 0.6, sp('right', 0.3, leaf('a'), leaf('b')), leaf('c')))],
  ['a', mv('c', 'a', 'down', 0.6), mv('b', 'a', 'right', 0.3)],
  'a split first child: its first pane stands in for it until it is split';

# --- menu and keys ----------------------------------------------------------

my @spaces = map { +{ workspace_id => $_->[0], label => $_->[1] } }
  ['w1', 'dotfiles'], ['w2', 'Code'], ['w5', 'wiki'];

is_deeply [menu(\@spaces, 'w2', '6:kelmo')], [
    'Move tab 6:kelmo to space:',
    '  1  dotfiles',
    '  2  Code  (here)',
    '  3  wiki',
    '  n  new space',
  ], 'the menu numbers spaces as the sidebar does, and marks this one';

my @ten = map { +{ workspace_id => "w$_", label => "s$_" } } 1 .. 10;
is scalar(() = menu(\@ten, 'w1', 'x')), 11, 'at most 9 spaces, one key each';

is target_for_key('1', \@spaces, 'w2'), 'w1', 'a digit picks the space at that position';
is target_for_key('3', \@spaces, 'w2'), 'w5', '... by position, not by id';
is target_for_key('2', \@spaces, 'w2'), undef, 'the space the tab is in: nothing to do';
is target_for_key('4', \@spaces, 'w2'), undef, 'past the last space: nothing';
is target_for_key('0', \@spaces, 'w2'), undef, '0 picks nothing';
is target_for_key('n', \@spaces, 'w2'), 'new', 'n: a new space';
is target_for_key("\e", \@spaces, 'w2'), undef, 'Esc cancels';
is target_for_key('', \@spaces, 'w2'), undef, 'no key (closed terminal) cancels';
is target_for_key('1', \@ten, 'w2'), 'w1', 'ten spaces: 1 is still the first';

# --- the first move ---------------------------------------------------------

is_deeply first_destination('w5', '6:kelmo'), { type => 'new_tab', workspace_id => 'w5', label => '6:kelmo' },
  'a new tab in the chosen space, under the same name';
is_deeply first_destination('w5', '3'), { type => 'new_tab', workspace_id => 'w5', label => undef },
  "a name of digits is herdr's auto-name: the new tab gets its own";
is_deeply first_destination('new', '6:kelmo'), { type => 'new_workspace', tab_label => '6:kelmo' },
  'a new space gets no name, so herdr names it after its folder';
is_deeply first_destination('new', '2'), { type => 'new_workspace', tab_label => undef },
  '... and an auto-named tab stays auto-named there too';

done_testing;
