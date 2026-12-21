config:
  opensearch_dashboards.yml: |
    opensearch:
      ssl:
        # the local opensearch uses a self-signed certificate
        verificationMode: none
      username: kibanaserver
      password: kibanaserver
      requestHeadersWhitelist:
      - "securitytenant"
      - "authorization"
    server:
      name: opensearch-dashboards
      host: 0.0.0.0
      # 100 MiB to avoid 413s when refreshing field lists
      maxPayloadBytes: 104857600
      ssl:
        # TLS is handled at the ingress level
        enabled: false
    opensearch_security:
      auth:
        type: openid
      openid:
        connect_url: https://lagoon-keycloak.${INGRESS_IP}.nip.io/auth/realms/lagoon/.well-known/openid-configuration
        client_id: lagoon-opendistro-security
        client_secret: "${OPENSEARCH_CLIENT_SECRET}"
        base_redirect_url: https://opensearch.${INGRESS_IP}.nip.io
        scope: "profile email"
      cookie:
        password: "${OPENSEARCH_COOKIE_PASSWORD}"
        secure: "true"
      multitenancy:
        enabled: true
        tenants:
          enable_global: true
          enable_private: false
          preferred:
          - "admin_tenant"

ingress:
  enabled: true
  annotations:
    kubernetes.io/tls-acme: "true"
  hosts:
    - host: opensearch.${INGRESS_IP}.nip.io
      paths:
        - path: /
          backend:
            serviceName: ""
            servicePort: ""
  tls:
    - secretName: opensearch-dashboards-tls
      hosts:
        - opensearch.${INGRESS_IP}.nip.io

extraEnvs:
  - name: OPENSEARCH_CLIENT_SECRET
    valueFrom:
      secretKeyRef:
        name: opensearch-dashboards-secrets
        key: opensearch_client_secret
  - name: OPENSEARCH_COOKIE_PASSWORD
    valueFrom:
      secretKeyRef:
        name: opensearch-dashboards-secrets
        key: opensearch_cookie_password