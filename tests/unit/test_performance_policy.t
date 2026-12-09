#!/usr/bin/env perl

# nimble_performance_policy: name → id lookup and POST volumes perfpolicy_id on create.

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
  sub APIVER { 14 }
  sub APIAGE { 5 }
  $INC{'PVE/Storage.pm'} = 1;
}

BEGIN {
  package PVE::Storage::Plugin;
  our @SHARED_STORAGE;
  sub get_next_vm_diskname { return 'vm-100-disk-0'; }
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
my $create_body;

{
  no warnings 'redefine';
  *PVE::Storage::Custom::NimbleStoragePlugin::nimble_api_call = sub {
    my ( $scfg, $method, $path, $body, $storeid ) = @_;
    push @api_calls, { method => $method, path => $path, body => $body };
    if ( $method eq 'GET' && $path =~ m{^performance_policies\?} ) {
      return {
        data => [
          { id => 'pp-other', name => 'Other' },
          { id => 'pp-sql',   name => 'SQL Server' },
        ],
      };
    }
    if ( $method eq 'POST' && $path eq 'volumes' ) {
      $create_body = $body;
      return {
        data => {
          id            => 'vol-1',
          serial_number => 'a' x 32,
          name          => $body->{ name },
        },
      };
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
}

subtest 'nimble_get_performance_policy_id matches exact name' => sub {
  @api_calls = ();
  is(
    PVE::Storage::Custom::NimbleStoragePlugin::nimble_get_performance_policy_id(
      {}, 'SQL Server', 'nimble1'
    ),
    'pp-sql',
    'returns id for exact name match',
  );
  is(
    PVE::Storage::Custom::NimbleStoragePlugin::nimble_get_performance_policy_id(
      {}, 'Missing', 'nimble1'
    ),
    undef,
    'returns undef when name is absent',
  );
  is(
    PVE::Storage::Custom::NimbleStoragePlugin::nimble_get_performance_policy_id(
      {}, '', 'nimble1'
    ),
    undef,
    'empty name skips API',
  );
};

subtest 'nimble_create_volume sets perfpolicy_id from config' => sub {
  @api_calls  = ();
  $create_body = undef;
  ok(
    $pkg->nimble_create_volume(
      { nimble_performance_policy => 'SQL Server' },
      'vm-100-disk-0',
      1024 * 1024 * 1024,
      'nimble1',
    ),
    'create succeeds with configured policy',
  );
  is( $create_body->{ perfpolicy_id }, 'pp-sql', 'POST volumes includes perfpolicy_id' );
  ok( !( grep { $_->{ path } =~ /folders/ } @api_calls ), 'no folder lookup when unset' );
};

subtest 'nimble_create_volume omits perfpolicy_id when unset' => sub {
  @api_calls   = ();
  $create_body = undef;
  ok(
    $pkg->nimble_create_volume( {}, 'vm-100-disk-1', 1024 * 1024 * 1024, 'nimble1' ),
    'create succeeds without policy',
  );
  ok( !exists $create_body->{ perfpolicy_id }, 'POST volumes has no perfpolicy_id' );
  ok( !( grep { $_->{ path } =~ /performance_policies/ } @api_calls ),
    'no performance_policies lookup when unset' );
};

subtest 'nimble_create_volume dies when policy name is missing on array' => sub {
  eval {
    $pkg->nimble_create_volume(
      { nimble_performance_policy => 'DoesNotExist' },
      'vm-100-disk-2',
      1024 * 1024 * 1024,
      'nimble1',
    );
  };
  like( $@, qr/performance policy "DoesNotExist" not found/, 'dies with clear error' );
};

done_testing();
