#!/usr/bin/perl
# tmux's move-window for herdr, bound to prefix+. (see config.toml): move the
# focused tab, panes and splits, to another space. `show` is the plugin
# action; `pick` runs inside its popup, which lists the spaces numbered as
# the sidebar does: 1-9 moves the tab there, n to a new space, any other key
# cancels. Focus stays where it is, as in tmux.
#
# herdr has no call that moves a tab to another space: tab.move only
# reorders, and layout.apply builds a layout from new shells. So the panes
# move one by one, their programs still running: the first opens a tab in
# the chosen space, and each of the others splits the pane that stands in
# for its region, at the same ratio. The tab left behind closes with its
# last pane, and its space with its last tab.
use strict;
use warnings;
use List::Util qw(max);
BEGIN { unshift @INC, __FILE__ =~ m{^(.*)/} ? $1 : '.' }
use Panes;

# --- pure layer -------------------------------------------------------------

sub first_pane {
    my ($node) = @_;
    $node = $node->{first} while $node->{type} eq 'split';
    return $node->{pane_id};
}

# The moves that rebuild layout.export's tree: the pane that opens the tab,
# then one split per split node. A split's two regions are held by the first
# pane of each side, so the second side's first pane splits the first
# side's; then each side is split in its own region.
sub rebuild_moves {
    my ($root) = @_;
    my $splits;
    $splits = sub {
        my ($n) = @_;
        return () unless $n->{type} eq 'split';
        return (
            { pane => first_pane($n->{second}), target => first_pane($n->{first}),
              split => $n->{direction}, ratio => $n->{ratio} },
            $splits->($n->{first}), $splits->($n->{second}),
        );
    };
    return (first_pane($root), $splits->($root));
}

sub shown { my @s = @{ $_[0] }; splice @s, 9; @s }

# The popup's lines: the spaces in sidebar order, the tab's own marked.
sub menu {
    my ($spaces, $here, $label) = @_;
    my $n = 0;
    return (
        "Move tab $label to space:",
        (map { sprintf '  %d  %s%s', ++$n, $_->{label}, $_->{workspace_id} eq $here ? '  (here)' : '' } shown($spaces)),
        '  n  new space',
    );
}

# A space id, 'new', or undef for nothing to do.
sub target_for_key {
    my ($key, $spaces, $here) = @_;
    return 'new' if $key eq 'n';
    return undef unless $key =~ /\A[1-9]\z/;
    my $s = (shown($spaces))[ $key - 1 ] or return undef;
    return $s->{workspace_id} eq $here ? undef : $s->{workspace_id};
}

# Where the first pane goes. A name of digits is herdr's auto-name (the
# tab's position), so it is not passed on; nor is a name for a new space,
# which herdr then names after its folder.
sub first_destination {
    my ($target, $label) = @_;
    $label = undef if $label =~ /\A\d+\z/;
    return $target eq 'new'
      ? { type => 'new_workspace', tab_label => $label }
      : { type => 'new_tab', workspace_id => $target, label => $label };
}

# --- talking to herdr -------------------------------------------------------

sub snapshot { (api('session.snapshot', {}) // die "move-tab: no snapshot\n")->{snapshot} }

sub tab_info {
    my ($s, $tab) = @_;
    my ($t) = grep { $_->{tab_id} eq $tab } @{ $s->{tabs} };
    return $t // die "move-tab: no tab $tab\n";
}

# The plugin action: open the popup, sized to the menu, for the focused tab.
sub show {
    my $s = snapshot();
    my $t = tab_info($s, $s->{focused_tab_id});
    my @lines = menu($s->{workspaces}, $t->{workspace_id}, $t->{label});
    api('plugin.pane.open', {
        plugin_id  => Panes::PLUGIN_ID, entrypoint => 'move-tab',
        width      => max(map { length } @lines) + 6, height => @lines + 2,
        env        => { MOVE_TAB => $t->{tab_id} },
    }) or die "move-tab: popup refused\n";
}

# A refused move is not an API error: it comes back unchanged, with a reason.
sub move {
    my ($pane, $dest) = @_;
    my ($r, $err) = api('pane.move', { pane_id => $pane, destination => $dest });
    my $m = $r ? $r->{move_result} : {};
    return $m->{pane} if $m->{changed};
    my $why = $err ? $err->{message} // json()->encode($err) : $m->{reason} // 'no reply';
    die "move-tab: moving $pane: $why\n";
}

sub move_tab {
    my ($tab, $target, $label) = @_;
    my $lay = (api('layout.export', { tab_id => $tab }) // die "move-tab: cannot export $tab\n")->{layout};
    # herdr moves no pane out of a zoomed tab (reason zoomed_tab).
    api('pane.zoom', { pane_id => $lay->{focused_pane_id}, mode => 'off' }) if $lay->{zoomed};
    my ($first, @splits) = rebuild_moves($lay->{root});
    my $p = move($first, first_destination($target, $label));
    my ($new_tab, %new) = ($p->{tab_id}, $first => $p->{pane_id});
    for my $m (@splits) {
        $new{ $m->{pane} } = move($m->{pane}, {
            type => 'tab', tab_id => $new_tab, split => $m->{split},
            target_pane_id => $new{ $m->{target} }, ratio => $m->{ratio},
        })->{pane_id};
    }
    my $zoom = $lay->{zoomed} && $new{ $lay->{focused_pane_id} } or return;
    # pane.zoom focuses the pane too; tmux leaves focus where it was.
    my $here = snapshot()->{focused_pane_id};
    api('pane.zoom', { pane_id => $zoom, mode => 'on' });
    api('pane.focus', { pane_id => $here }) if $here;
}

# Inside the popup, its terminal already raw (herdr-plugin.toml): show the
# menu, take one key, move. An error stays on screen until a key is pressed.
sub pick {
    my $tab = $ENV{MOVE_TAB} // die "move-tab: MOVE_TAB unset\n";
    my $s = snapshot();
    my $t = tab_info($s, $tab);
    binmode STDOUT, ':encoding(UTF-8)';    # labels are characters, decoded from the API
    $| = 1;
    print join("\r\n", menu($s->{workspaces}, $t->{workspace_id}, $t->{label}));
    sysread STDIN, my $key, 1;
    my $target = target_for_key($key // '', $s->{workspaces}, $t->{workspace_id}) // return;
    return if eval { move_tab($tab, $target, $t->{label}); 1 };
    print "\r\n\r\n$@\rpress a key";
    sysread STDIN, $key, 1;
}

unless (caller) {
    my $mode = shift // '';
    if    ($mode eq 'show') { show() }
    elsif ($mode eq 'pick') { pick() }
    else                    { die "usage: move-tab.pl show|pick\n" }
}
1;
