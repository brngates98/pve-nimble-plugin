#!/usr/bin/env perl

# Offline coverage for volume-collection attach, RAM-snapshot path resolve, and LXC/rootdir naming.
# Live sync-rep / RAM / LXC field validation still needs a real array — these guard regressions.

use strict;
use warnings;
use Test::More;

BEGIN {
  package PVE::JSONSchema;
  $INC{'PVE/JSONSchema.pm'} = 1;
}

BEGIN {
  package PVE::INotify;
  sub nodename { return 'testnode'; }
  $INC{'PVE/INotify.pm'} = 1;
}

BEGIN {
  package PVE::Storage;
  sub APIVER { 17 }
  sub APIAGE { 8 }
  $INC{'PVE/Storage.pm'} = 1;
}

BEGIN {
  package PVE::Storage::Plugin;
  our @SHARED_STORAGE;
  sub get_next_vm_diskname { return 'vm-100-disk-0'; }
  sub guest_volume_vtype {
    my ( $c, $format, $name ) = @_;
    return 'images' if $c->can('api') && $c->api() < 17;
    return 'vm-state' if defined($name) && $name =~ m/^vm-\d+-state-/;
    return 'vm-vol';
  }
  $INC{'PVE/Storage/Plugin.pm'} = 1;
}

BEGIN {
  package PVE::Tools;
  use Exporter 'import';
  our @EXPORT_OK = qw(file_read_firstline run_command file_get_contents file_set_contents);
  sub file_read_firstline { return ''; }
  sub file_get_contents   { return ''; }
  sub file_set_contents   { return 1; }
  sub run_command         { return 1; }
  sub run_with_timeout    { my ( $t, $code ) = @_; return $code->(); }
  $INC{'PVE/Tools.pm'} = 1;
}

require './NimbleStoragePlugin.pm';

my $pkg = 'PVE::Storage::Custom::NimbleStoragePlugin';
my @api_calls;
my $create_put_body;
my $activate_called = 0;
my $path_lookup_n   = 0;
my $fake_block_path;

{
  no warnings 'redefine';
  *PVE::Storage::Custom::NimbleStoragePlugin::nimble_api_call = sub {
    my ( $scfg, $method, $path, $body, $storeid ) = @_;
    push @api_calls, { method => $method, path => $path, body => $body };
    if ( $method eq 'GET' && $path =~ m{^volume_collections\?} ) {
      return {
        data => [
          { id => 'vc-other', name => 'other' },
          { id => 'vc-async', name => 'pve-async' },
        ],
      };
    }
    if ( $method eq 'POST' && $path eq 'volumes' ) {
      return {
        data => {
          id            => 'vol-1',
          serial_number => 'b' x 32,
          name          => $body->{ name },
        },
      };
    }
    if ( $method eq 'PUT' && $path =~ m{^volumes/} ) {
      $create_put_body = $body;
      return { data => { id => 'vol-1' } };
    }
    if ( $method eq 'POST' && $path eq 'access_control_records' ) {
      return { data => { id => 'acr-1' } };
    }
    die "unexpected API call: $method $path\n";
  };
  *PVE::Storage::Custom::NimbleStoragePlugin::nimble_ensure_initiator_group_id = sub {
    return 'ig-1';
  };
  *PVE::Storage::Custom::NimbleStoragePlugin::nimble_post_access_control_record_idempotent = sub {
    return 1;
  };
  *PVE::Storage::Custom::NimbleStoragePlugin::get_device_path_wwid = sub {
    $path_lookup_n++;
    return ( '', '' ) if $path_lookup_n == 1 && !$fake_block_path;
    return ( $fake_block_path // '/dev/mapper/nimble-test', '2' . ( 'b' x 32 ) );
  };
  *PVE::Storage::Custom::NimbleStoragePlugin::activate_volume = sub {
    $activate_called++;
    $fake_block_path = '/dev/mapper/nimble-test';
    return 1;
  };
}

subtest 'volume collection lookup + attach on create' => sub {
  @api_calls       = ();
  $create_put_body = undef;
  ok(
    $pkg->nimble_create_volume(
      { nimble_volume_collection => 'pve-async' },
      'vm-100-disk-0',
      1024 * 1024 * 1024,
      'nimble1',
    ),
    'create with volume collection succeeds',
  );
  ok( ( grep { $_->{ method } eq 'GET' && $_->{ path } =~ /volume_collections/ } @api_calls ),
    'looks up volume_collections by name' );
  is_deeply( $create_put_body, { volcoll_id => 'vc-async' }, 'PUT volumes attaches volcoll_id' );
};

subtest 'missing volume collection warns and does not fail create' => sub {
  @api_calls       = ();
  $create_put_body = undef;
  my $warn = '';
  local $SIG{__WARN__} = sub { $warn .= $_[0] };
  ok(
    $pkg->nimble_create_volume(
      { nimble_volume_collection => 'missing-coll' },
      'vm-100-disk-1',
      1024 * 1024 * 1024,
      'nimble1',
    ),
    'create still succeeds when collection is missing',
  );
  ok( !defined $create_put_body, 'no volcoll_id PUT when collection missing' );
  like( $warn, qr/nimble_volume_collection "missing-coll" not found/, 'warns operator' );
};

subtest 'parse_volname: vm-state (RAM snapshot) and CT-style disk names' => sub {
  # CT root volumes on block storage use the same vm-<id>-disk-* naming as VM disks
  # (in-tree LVM/RBD); guest_volume_vtype returns vm-vol for raw. rootdir is a content
  # type, not a parse_volname vtype.
  is( ( $pkg->parse_volname('vm-101-state-premigrate') )[0], 'vm-state', 'RAM state volume is vm-state' );
  is( ( $pkg->parse_volname('vm-101-state-premigrate') )[2], 101,        'vmid from state volname' );
  is( ( $pkg->parse_volname('vm-55-disk-0') )[0],            'vm-vol',   'CT/VM disk is vm-vol on APIVER 17+' );
  my $pd = $pkg->plugindata();
  ok( $pd->{content}[0]{rootdir}, 'plugindata allows rootdir content' );
  ok( $pd->{content}[0]{'ct-vol'}, 'plugindata allows ct-vol on APIVER 17+' );
};

subtest 'nimble_resolve_block_path activates when LUN not yet visible' => sub {
  $activate_called = 0;
  $path_lookup_n   = 0;
  $fake_block_path = undef;
  my ( $path, $wwid ) = $pkg->nimble_resolve_block_path_for_volname(
    {}, 'vm-100-state-snap1', 'nimble1'
  );
  is( $activate_called, 1, 'activate_volume called when first path lookup misses' );
  is( $path, '/dev/mapper/nimble-test', 'returns block path after activate' );
  like( $wwid, qr/^2b+/, 'returns derived WWID' );
};

subtest 'nimble_resolve_block_path skips activate when block path already exists' => sub {
  $activate_called = 0;
  $path_lookup_n   = 0;
  my $block =
      ( -b '/dev/loop0' )  ? '/dev/loop0'
    : ( -b '/dev/disk0' )  ? '/dev/disk0'
    : ( -b '/dev/sda' )    ? '/dev/sda'
    :                        undef;
  if ( !$block ) {
    pass('no local block device to exercise -b short-circuit (activate-on-miss covered above)');
    return;
  }
  no warnings 'redefine';
  local *PVE::Storage::Custom::NimbleStoragePlugin::get_device_path_wwid = sub {
    $path_lookup_n++;
    return ( $block, '2' . ( 'd' x 32 ) );
  };
  my ($path) = $pkg->nimble_resolve_block_path_for_volname( {}, 'vm-100-disk-0', 'nimble1' );
  is( $activate_called, 0, 'no activate when block path already exists' );
  is( $path, $block, 'returns existing block path' );
};

done_testing();
