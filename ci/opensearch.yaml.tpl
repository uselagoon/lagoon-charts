singleNode: true
replicas: 1

opensearchJavaOpts: "-Xmx512m -Xms512m"

resources:
  requests:
    cpu: "250m"
    memory: "1Gi"
  limits:
    cpu: "1000m"
    memory: "2Gi"

persistence:
  enabled: true
  size: 2Gi

# the http certificate is issued by cert-manager so that it is valid for the
# opensearch service names (the demo certificate is only valid for localhost)
extraVolumes:
  - name: http-tls
    secret:
      secretName: opensearch-http-tls
extraVolumeMounts:
  - name: http-tls
    mountPath: /usr/share/opensearch/config/http-tls
    readOnly: true

securityConfig:
  internalUsersSecret: opensearch-security-internalusers
  config:
    dataComplete: false
    data:
      config.yml: |-
        _meta:
          type: "config"
          config_version: 2
        config:
          dynamic:
            do_not_fail_on_forbidden: true
            authc:
              basic_internal_auth_domain:
                description: "Authenticate via HTTP Basic against internal users database"
                http_enabled: true
                transport_enabled: false
                order: 0
                http_authenticator:
                  type: basic
                  challenge: false
                authentication_backend:
                  # internal_users.yml
                  type: intern
              openid_auth_domain:
                order: 1
                http_authenticator:
                  type: openid
                  challenge: false
                  config:
                    subject_key: preferred_username
                    roles_key: groups
                    openid_connect_url: https://lagoon-keycloak.${INGRESS_IP}.nip.io/auth/realms/lagoon/.well-known/openid-configuration
                    openid_connect_idp:
                      enable_ssl: true
                      verify_hostnames: false
                      pemtrustedcas_filepath: /etc/ssl/certs/ca-certificates.crt
                authentication_backend:
                  # already authenticated via oidc
                  type: noop

      roles_mapping.yml: |-
        _meta:
          type: "rolesmapping"
          config_version: 2
        # this gives access to opendistro-security management
        all_access:
          backend_roles:
          - admin
          - platform-owner
          - platform-viewer
          - platform-organization-owner
        kibana_server:
          reserved: true
          users:
          - kibanaserver
        kibana_user:
          users:
          - '*'
        prometheus_exporter:
          reserved: true
          users:
          - prometheusexporter
