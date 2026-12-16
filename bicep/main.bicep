// ============================================================================
// VULNERABLE BY DESIGN - FOR IaC SCANNER TESTING ONLY. DO NOT DEPLOY.
// Each resource has deliberate misconfigurations, marked with "VULN:".
// ============================================================================

param location string = resourceGroup().location
param prefix string = 'uwtest'

// VULN: hardcoded admin credentials (fake values, for secret/IaC detection)
param sqlAdminLogin string = 'sqladmin'
param sqlAdminPassword string = 'P@ssw0rd1234!'
param vmAdminPassword string = 'SuperSecret123!'

// ----------------------------------------------------------------------------
// Storage account
// ----------------------------------------------------------------------------
resource storage 'Microsoft.Storage/storageAccounts@2023-01-01' = {
  name: '${prefix}stor${uniqueString(resourceGroup().id)}'
  location: location
  sku: {
    name: 'Standard_LRS' // VULN: no geo-redundancy
  }
  kind: 'StorageV2'
  properties: {
    allowBlobPublicAccess: true // VULN: anonymous blob access allowed
    minimumTlsVersion: 'TLS1_0' // VULN: weak TLS
    supportsHttpsTrafficOnly: false // VULN: HTTP allowed
    allowSharedKeyAccess: true // VULN: shared key auth enabled
    publicNetworkAccess: 'Enabled' // VULN: public network access
    networkAcls: {
      defaultAction: 'Allow' // VULN: no network restrictions
      bypass: 'AzureServices'
    }
    encryption: {
      services: {
        blob: { enabled: true }
        file: { enabled: true }
      }
      keySource: 'Microsoft.Storage' // VULN: no customer-managed key
    }
  }
}

resource blobService 'Microsoft.Storage/storageAccounts/blobServices@2023-01-01' = {
  parent: storage
  name: 'default'
  properties: {
    deleteRetentionPolicy: {
      enabled: false // VULN: no soft delete for blobs
    }
  }
}

resource publicContainer 'Microsoft.Storage/storageAccounts/blobServices/containers@2023-01-01' = {
  parent: blobService
  name: 'public-data'
  properties: {
    publicAccess: 'Container' // VULN: container is publicly listable
  }
}

// ----------------------------------------------------------------------------
// Network security group
// ----------------------------------------------------------------------------
resource nsg 'Microsoft.Network/networkSecurityGroups@2023-04-01' = {
  name: '${prefix}-nsg'
  location: location
  properties: {
    securityRules: [
      {
        name: 'allow-ssh-any'
        properties: {
          priority: 100
          direction: 'Inbound'
          access: 'Allow'
          protocol: 'Tcp'
          sourceAddressPrefix: '*' // VULN: SSH open to the internet
          sourcePortRange: '*'
          destinationAddressPrefix: '*'
          destinationPortRange: '22'
        }
      }
      {
        name: 'allow-rdp-any'
        properties: {
          priority: 110
          direction: 'Inbound'
          access: 'Allow'
          protocol: 'Tcp'
          sourceAddressPrefix: 'Internet' // VULN: RDP open to the internet
          sourcePortRange: '*'
          destinationAddressPrefix: '*'
          destinationPortRange: '3389'
        }
      }
      {
        name: 'allow-all-inbound'
        properties: {
          priority: 120
          direction: 'Inbound'
          access: 'Allow'
          protocol: '*' // VULN: all ports, all protocols
          sourceAddressPrefix: '0.0.0.0/0'
          sourcePortRange: '*'
          destinationAddressPrefix: '*'
          destinationPortRange: '*'
        }
      }
    ]
  }
}

// ----------------------------------------------------------------------------
// Key Vault
// ----------------------------------------------------------------------------
resource keyVault 'Microsoft.KeyVault/vaults@2023-02-01' = {
  name: '${prefix}-kv-${uniqueString(resourceGroup().id)}'
  location: location
  properties: {
    tenantId: subscription().tenantId
    sku: {
      family: 'A'
      name: 'standard'
    }
    enableSoftDelete: false // VULN: soft delete disabled
    enablePurgeProtection: false // VULN: purge protection disabled
    enableRbacAuthorization: false // VULN: legacy access policies
    publicNetworkAccess: 'Enabled' // VULN: public network access
    networkAcls: {
      defaultAction: 'Allow' // VULN: no firewall
      bypass: 'AzureServices'
    }
    accessPolicies: [
      {
        tenantId: subscription().tenantId
        objectId: '00000000-0000-0000-0000-000000000000'
        permissions: {
          keys: [ 'all' ] // VULN: over-permissive access policy
          secrets: [ 'all' ]
          certificates: [ 'all' ]
        }
      }
    ]
  }
}

resource kvSecret 'Microsoft.KeyVault/vaults/secrets@2023-02-01' = {
  parent: keyVault
  name: 'db-password'
  properties: {
    value: sqlAdminPassword // VULN: no expiration date set
  }
}

// ----------------------------------------------------------------------------
// Azure SQL
// ----------------------------------------------------------------------------
resource sqlServer 'Microsoft.Sql/servers@2022-05-01-preview' = {
  name: '${prefix}-sql-${uniqueString(resourceGroup().id)}'
  location: location
  properties: {
    administratorLogin: sqlAdminLogin
    administratorLoginPassword: sqlAdminPassword // VULN: hardcoded password, no Entra-only auth
    minimalTlsVersion: '1.0' // VULN: weak TLS
    publicNetworkAccess: 'Enabled' // VULN: public network access
  }
}

resource sqlFirewallAll 'Microsoft.Sql/servers/firewallRules@2022-05-01-preview' = {
  parent: sqlServer
  name: 'allow-all'
  properties: {
    startIpAddress: '0.0.0.0' // VULN: open to every IP address
    endIpAddress: '255.255.255.255'
  }
}

resource sqlAuditing 'Microsoft.Sql/servers/auditingSettings@2022-05-01-preview' = {
  parent: sqlServer
  name: 'default'
  properties: {
    state: 'Disabled' // VULN: auditing disabled
  }
}

resource sqlDb 'Microsoft.Sql/servers/databases@2022-05-01-preview' = {
  parent: sqlServer
  name: 'appdb'
  location: location
  sku: {
    name: 'Basic'
  }
}

resource sqlTde 'Microsoft.Sql/servers/databases/transparentDataEncryption@2022-05-01-preview' = {
  parent: sqlDb
  name: 'current'
  properties: {
    state: 'Disabled' // VULN: TDE disabled
  }
}

// ----------------------------------------------------------------------------
// App Service
// ----------------------------------------------------------------------------
resource appPlan 'Microsoft.Web/serverfarms@2022-09-01' = {
  name: '${prefix}-plan'
  location: location
  sku: {
    name: 'B1'
  }
  kind: 'linux'
  properties: {
    reserved: true
  }
}

resource webApp 'Microsoft.Web/sites@2022-09-01' = {
  name: '${prefix}-web-${uniqueString(resourceGroup().id)}'
  location: location
  properties: {
    serverFarmId: appPlan.id
    httpsOnly: false // VULN: HTTP allowed
    clientCertEnabled: false // VULN: no client certificates
    siteConfig: {
      linuxFxVersion: 'NODE|14-lts' // VULN: end-of-life runtime
      minTlsVersion: '1.0' // VULN: weak TLS
      ftpsState: 'AllAllowed' // VULN: plain FTP allowed
      remoteDebuggingEnabled: true // VULN: remote debugging on
      http20Enabled: false
      appSettings: [
        {
          name: 'DB_PASSWORD'
          value: sqlAdminPassword // VULN: secret in plain app settings
        }
      ]
    }
  }
  // VULN: no managed identity configured
}

// ----------------------------------------------------------------------------
// Virtual machine (password auth, public IP)
// ----------------------------------------------------------------------------
resource vnet 'Microsoft.Network/virtualNetworks@2023-04-01' = {
  name: '${prefix}-vnet'
  location: location
  properties: {
    addressSpace: {
      addressPrefixes: [ '10.0.0.0/16' ]
    }
    subnets: [
      {
        name: 'default'
        properties: {
          addressPrefix: '10.0.0.0/24'
          networkSecurityGroup: {
            id: nsg.id
          }
        }
      }
    ]
  }
}

resource publicIp 'Microsoft.Network/publicIPAddresses@2023-04-01' = {
  name: '${prefix}-pip'
  location: location
  sku: {
    name: 'Basic'
  }
  properties: {
    publicIPAllocationMethod: 'Dynamic' // VULN: VM directly exposed via public IP
  }
}

resource nic 'Microsoft.Network/networkInterfaces@2023-04-01' = {
  name: '${prefix}-nic'
  location: location
  properties: {
    ipConfigurations: [
      {
        name: 'ipconfig1'
        properties: {
          subnet: {
            id: vnet.properties.subnets[0].id
          }
          privateIPAllocationMethod: 'Dynamic'
          publicIPAddress: {
            id: publicIp.id
          }
        }
      }
    ]
  }
}

resource vm 'Microsoft.Compute/virtualMachines@2023-03-01' = {
  name: '${prefix}-vm'
  location: location
  properties: {
    hardwareProfile: {
      vmSize: 'Standard_B1s'
    }
    osProfile: {
      computerName: '${prefix}-vm'
      adminUsername: 'azureuser'
      adminPassword: vmAdminPassword // VULN: hardcoded password
      linuxConfiguration: {
        disablePasswordAuthentication: false // VULN: password SSH login allowed
      }
    }
    storageProfile: {
      imageReference: {
        publisher: 'Canonical'
        offer: '0001-com-ubuntu-server-jammy'
        sku: '22_04-lts'
        version: 'latest'
      }
      osDisk: {
        createOption: 'FromImage'
        managedDisk: {
          storageAccountType: 'Standard_LRS'
        }
      }
    }
    securityProfile: {
      encryptionAtHost: false // VULN: no encryption at host
    }
    networkProfile: {
      networkInterfaces: [
        {
          id: nic.id
        }
      ]
    }
  }
}

output storageEndpoint string = storage.properties.primaryEndpoints.blob
output sqlPassword string = sqlAdminPassword // VULN: secret exposed in outputs
