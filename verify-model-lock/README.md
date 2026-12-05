# Verify a signed model lock in GitHub Actions

Use an x86-64 Linux runner with Bash, curl, jq and OpenSSL. The action installs a
pinned native hbay and verifies its Ed25519 release manifest and binary digest.
It verifies the lock against a caller-supplied trusted publisher JWKS before
downloading any model, verifies each installed file and checks the lock and
files again offline.

After checking out your repository, use
`barneywohl/homebrew-hbay/verify-model-lock@<reviewed-commit-sha>`. Set
`publisher-jwks` to the trusted public key file. The action defaults to
`hb.lock` and writes files under `models`. Pin the action to a full commit SHA
and keep the private signing key off the runner.

See [the signed model lock guide](https://huggingbay.xyz/docs/signed-model-lock.md)
for creating a signed lock.
