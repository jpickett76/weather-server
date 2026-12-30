#!/bin/sh
# Creates .env with fresh secrets. Safe to run again: it never overwrites an existing .env.
set -eu
cd "$(dirname "$0")"
if [ -f .env ]; then echo ".env already exists, leaving it alone."; exit 0; fi

printf "Contact email to send to the National Weather Service: "
read -r email
case "$email" in *@*.*) ;; *) echo "That doesn't look like an email address."; exit 1 ;; esac

secret() { od -An -N"$1" -tx1 /dev/urandom | tr -d ' \n'; }
umask 077
sed -e "s|^POSTGRES_PASSWORD=.*|POSTGRES_PASSWORD=$(secret 24)|" \
    -e "s|^SECRET_KEY_BASE=.*|SECRET_KEY_BASE=$(secret 64)|" \
    -e "s|^CONTACT_EMAIL=.*|CONTACT_EMAIL=$(printf %s "$email" | sed 's/[&|\\]/\\&/g')|" .env.example > .env
echo "Done. Next: docker compose up -d --build"
