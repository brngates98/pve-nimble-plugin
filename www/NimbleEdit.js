// HPE Nimble Storage Plugin — GUI Integration for Proxmox VE
// Adds "HPE Nimble" to the Storage Add dropdown and enables the Edit dialog.
// HPE Alletra 5000/6000 use this same entry (NimbleOS REST API, storage type nimble).
//
// Deployed to: /usr/share/pve-manager/js/NimbleEdit.js
// Loaded via:  /usr/share/pve-manager/index.html.tpl  (injected by postinst)

// ---------------------------------------------------------------------------
// Main "General" storage configuration panel
// ---------------------------------------------------------------------------
Ext.define('PVE.storage.NimbleInputPanel', {
  extend: 'PVE.panel.StorageBase',

  type: 'nimble',

  onlineHelp: 'chapter_storage',

  onGetValues: function (values) {
    var me = this;

    // Only send password when the user typed a new one
    if (!values.password || values.password.length === 0 || values.password === '********') {
      delete values.password;
    }

    // Remove empty optional string fields; on Edit, tell the API to delete the key
    var optionalStrings = [
      'nimble_initiator_group',
      'nimble_vnprefix',
      'nimble_pool_name',
      'nimble_folder',
      'nimble_performance_policy',
      'nimble_volume_collection',
      'nimble_iscsi_discovery_ips',
    ];
    optionalStrings.forEach(function (key) {
      if (values[key] !== undefined && String(values[key]).length === 0) {
        delete values[key];
        if (!me.isCreate) {
          values['delete'] = (values['delete'] ? values['delete'] + ',' : '') + key;
        }
      }
    });

    // nimble_limit_iops / nimble_limit_mbps: -1 means unlimited.
    // Remove them when unset (empty) so the array keeps its current setting unchanged.
    ['nimble_limit_iops', 'nimble_limit_mbps'].forEach(function (key) {
      if (values[key] === undefined || String(values[key]).length === 0) {
        delete values[key];
        if (!me.isCreate) {
          values['delete'] = (values['delete'] ? values['delete'] + ',' : '') + key;
        }
      }
    });

    return me.callParent([values]);
  },

  initComponent: function () {
    var me = this;

    // ---- Column 1: connection ----
    me.column1 = [
      {
        xtype: me.isCreate ? 'textfield' : 'displayfield',
        name: 'nimble_address',
        value: '',
        fieldLabel: 'Array IP / DNS',
        allowBlank: false,
      },
      {
        xtype: me.isCreate ? 'textfield' : 'displayfield',
        name: 'username',
        value: '',
        fieldLabel: gettext('Username'),
        allowBlank: false,
      },
      {
        xtype: 'textfield',
        inputType: 'password',
        name: 'password',
        value: me.isCreate ? '' : '********',
        emptyText: me.isCreate ? gettext('Required') : '',
        fieldLabel: gettext('Password'),
        allowBlank: !me.isCreate,
      },
      {
        // Nimble iSCSI volumes are block devices — only disk images (VM) and
        // container root volumes (rootdir) are meaningful content types.
        xtype: 'pveContentTypeSelector',
        name: 'content',
        value: ['images', 'rootdir'],
        multiSelect: true,
        fieldLabel: gettext('Content'),
        allowBlank: false,
        cts: ['images', 'rootdir'],
      },
    ];

    // ---- Column 2: volume placement ----
    me.column2 = [
      {
        xtype: 'textfield',
        name: 'nimble_vnprefix',
        fieldLabel: 'Volume Name Prefix',
        emptyText: 'pve',
        allowBlank: true,
      },
      {
        xtype: 'textfield',
        name: 'nimble_pool_name',
        fieldLabel: 'Pool Name',
        emptyText: gettext('Default pool'),
        allowBlank: true,
      },
      {
        xtype: 'textfield',
        name: 'nimble_folder',
        fieldLabel: 'Folder',
        emptyText: gettext('None (root)'),
        allowBlank: true,
      },
      {
        // Applied to newly created volumes via perfpolicy_id on POST v1/volumes.
        // Leave empty for the array Default policy. Clones inherit the source volume's policy.
        xtype: 'textfield',
        name: 'nimble_performance_policy',
        fieldLabel: 'Performance Policy',
        emptyText: gettext('Default'),
        allowBlank: true,
      },
      {
        xtype: 'textfield',
        name: 'nimble_initiator_group',
        fieldLabel: 'Initiator Group',
        emptyText: gettext('Auto (from IQN)'),
        allowBlank: true,
      },
    ];

    // ---- Advanced column 1: optional settings ----
    me.advancedColumn1 = [
      {
        xtype: 'textfield',
        name: 'nimble_volume_collection',
        fieldLabel: 'Volume Collection',
        emptyText: gettext('None'),
        allowBlank: true,
      },
      {
        xtype: 'proxmoxintegerfield',
        name: 'nimble_token_ttl',
        fieldLabel: 'Session Token TTL (s)',
        value: 3600,
        minValue: 60,
        allowBlank: true,
        emptyText: '3600',
        deleteEmpty: !me.isCreate,
      },
      {
        xtype: 'proxmoxintegerfield',
        name: 'nimble_debug',
        fieldLabel: 'Debug Level (0-3)',
        value: 0,
        minValue: 0,
        maxValue: 3,
        allowBlank: true,
        emptyText: '0',
        deleteEmpty: !me.isCreate,
      },
      {
        // Comma-separated list of extra iSCSI discovery portals (host or host:port),
        // merged with portals auto-detected from the Nimble subnets API. With the
        // "Discovery Override" checkbox, ONLY these IPs are used (API skipped).
        // Accepts any mix of formats: 10.0.0.1  or  10.0.0.1:3260
        // Multiple portals: 10.0.0.1,10.0.0.2  or  10.0.0.1:3260,10.0.0.2:3260
        xtype: 'textfield',
        name: 'nimble_iscsi_discovery_ips',
        fieldLabel: 'Discovery Portals',
        emptyText: 'e.g. 10.0.0.1,10.0.0.2:3260  (merged with auto-detected)',
        allowBlank: true,
      },
      {
        // Opt-in: use ONLY the portals above; skip the Nimble subnets/network_interfaces
        // APIs so unreachable API-reported subnets cannot cause sendtargets timeouts.
        xtype: 'proxmoxcheckbox',
        name: 'nimble_iscsi_discovery_override',
        fieldLabel: 'Discovery Override',
        boxLabel: gettext('Use only the portals above'),
        uncheckedValue: 0,
        checked: false,
        deleteEmpty: !me.isCreate,
      },
    ];

    // ---- Advanced column 2: iSCSI / TLS / QoS ----
    me.advancedColumn2 = [
      {
        xtype: 'proxmoxcheckbox',
        name: 'nimble_check_ssl',
        fieldLabel: 'Verify TLS Certificate',
        uncheckedValue: 0,
        checked: false,
        deleteEmpty: !me.isCreate,
      },
      {
        xtype: 'proxmoxcheckbox',
        name: 'nimble_auto_iscsi_discovery',
        fieldLabel: 'Auto iSCSI Discovery',
        uncheckedValue: 0,
        checked: true,
        deleteEmpty: !me.isCreate,
      },
      {
        // IOPS limit applied to every new volume (and clone) via limit_iops on POST v1/volumes.
        // Valid range: 256–4294967294. Leave empty or set -1 for unlimited (default).
        // Does NOT retroactively change existing volumes.
        xtype: 'proxmoxintegerfield',
        name: 'nimble_limit_iops',
        fieldLabel: 'IOPS Limit (new volumes)',
        emptyText: gettext('Unlimited (-1)'),
        value: -1,
        minValue: -1,
        allowBlank: true,
        deleteEmpty: !me.isCreate,
      },
      {
        // Throughput limit in MB/s applied to every new volume (and clone) via limit_mbps.
        // Valid range: 1–4294967294. Leave empty or set -1 for unlimited (default).
        // Does NOT retroactively change existing volumes.
        xtype: 'proxmoxintegerfield',
        name: 'nimble_limit_mbps',
        fieldLabel: 'Throughput Limit MB/s',
        emptyText: gettext('Unlimited (-1)'),
        value: -1,
        minValue: -1,
        allowBlank: true,
        deleteEmpty: !me.isCreate,
      },
      {
        // Opt-in: also resolve volumes by their bare un-prefixed array name (volumes created
        // before the Volume Name Prefix was set). CAUTION: do not enable on multiple storages
        // that share one array separated only by prefix.
        xtype: 'proxmoxcheckbox',
        name: 'nimble_legacy_name_fallback',
        fieldLabel: 'Legacy Name Fallback',
        boxLabel: gettext('Manage pre-prefix volumes'),
        uncheckedValue: 0,
        checked: false,
        deleteEmpty: !me.isCreate,
      },
    ];

    me.callParent();
  },
});

// ---------------------------------------------------------------------------
// Register in PVE's storage schema — makes "HPE Nimble" appear in Add dropdown
// and enables the Edit dialog.
// ---------------------------------------------------------------------------
(function () {
  if (typeof PVE === 'undefined' || !PVE.Utils) {
    // Load-order failure must not be invisible: without this registration, "HPE Nimble"
    // silently disappears from the Add dropdown and Edit shows a blank dialog.
    console.error('NimbleEdit.js: PVE.Utils not defined — script loaded before pvemanagerlib.js? "HPE Nimble" storage panel not registered.');
    return;
  }
  // PVE 9.3+ builds the Add/Edit dialog for third-party plugins natively from the plugin's
  // metadata (GET /plugins/storage/plugin: titles, advanced/hidden fields, sensitive password,
  // display name). A storageSchema entry would take precedence over it, so step aside there and
  // only register this panel on older releases that have no native custom-plugin dialog.
  if (Ext.ClassManager.get('PVE.storage.CustomInputPanel')) {
    return;
  }
  if (!PVE.Utils.storageSchema) { PVE.Utils.storageSchema = {}; }
  PVE.Utils.storageSchema['nimble'] = {
    name: 'Nimble',
    ipanel: 'NimbleInputPanel',
    faIcon: 'database',
    backups: false,
  };
}());
