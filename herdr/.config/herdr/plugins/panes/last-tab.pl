#!/usr/bin/perl
# prefix+tab, bound in config.toml: back to the space and tab you left last,
# tmux's last-window across sessions. The pick is last_tab in Panes.pm, from
# the focus records the pane.focused hook keeps (copy-mode.pl); a tab or space
# switch counts, whoever made it. tab.focus switches the space too. Does
# nothing when no other tab has a record.
use strict;
use warnings;
BEGIN { unshift @INC, __FILE__ =~ m{^(.*)/} ? $1 : '.' }
use Panes;

my $s = (api('session.snapshot', {}) // die "last-tab: no snapshot\n")->{snapshot};
my $tab = last_tab($s->{panes}, $s->{focused_pane_id} // die("last-tab: no focused pane\n"), read_stamps()) // exit 0;
api('tab.focus', { tab_id => $tab }) // exit 1;
