#!/bin/zsh
# Crée (une seule fois) le certificat local « Notes Reunion (local) » qui signe l'appli.
# Intérêt : macOS garde l'autorisation du micro d'une version à l'autre (identité stable).
# La clé privée va directement dans le trousseau de session ; aucun fichier ne reste sur le disque.
set -euo pipefail
NOM="Notes Reunion (local)"
if security find-identity -p codesigning | grep -q "\"$NOM\""; then
  echo "✓ Certificat « $NOM » déjà présent."
  exit 0
fi
D=$(mktemp -d)
trap 'rm -rf "$D"' EXIT
cat > "$D/cfg" <<EOF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NOM
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
EOF
P=$(head -c 24 /dev/urandom | base64 | tr -dc 'A-Za-z0-9')
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$D/cfg" -keyout "$D/k.pem" -out "$D/c.pem" 2>/dev/null
/usr/bin/openssl pkcs12 -export -inkey "$D/k.pem" -in "$D/c.pem" -out "$D/c.p12" -passout "pass:$P"
security import "$D/c.p12" -k ~/Library/Keychains/login.keychain-db -P "$P" -T /usr/bin/codesign >/dev/null
echo "✓ Certificat « $NOM » créé."
