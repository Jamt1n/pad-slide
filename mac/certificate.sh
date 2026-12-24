#!/bin/sh
# Makes the certificate that signs the releases, once, in the login keychain. macOS remembers the permissions by this
# certificate, and the app accepts only updates that carry it. If it is lost, everyone has to download the next version
# by hand and allow Accessibility again, so keep a backup (Keychain Access: export "PadSlide Release" as a .p12 file).
# It holds no name except "PadSlide Release". Nobody vouches for it, so macOS still warns when the app is first opened.
set -eu
NAME="PadSlide Release"
if security find-certificate -c "$NAME" >/dev/null 2>&1; then echo "\"$NAME\" is already in the keychain"; exit 1; fi
umask 077; T=$(mktemp -d); trap 'rm -f "$T"/*; rmdir "$T"' EXIT
cat > "$T/c.cnf" <<C
[req]
distinguished_name=d
x509_extensions=x
prompt=no
[d]
CN=$NAME
[x]
basicConstraints=critical,CA:false
keyUsage=critical,digitalSignature
extendedKeyUsage=critical,codeSigning
C
P=$(/usr/bin/openssl rand -hex 16)
/usr/bin/openssl req -x509 -newkey rsa:3072 -sha256 -nodes -days 9125 -config "$T/c.cnf" -keyout "$T/k.pem" -out "$T/c.pem" 2>/dev/null
/usr/bin/openssl pkcs12 -export -name "$NAME" -inkey "$T/k.pem" -in "$T/c.pem" -out "$T/c.p12" -passout "pass:$P"
security import "$T/c.p12" -k "$(security login-keychain | tr -d ' "')" -P "$P" -T /usr/bin/codesign
echo "The first time codesign uses it, macOS asks for your password. Choose Always Allow."
