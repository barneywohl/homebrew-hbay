# syntax=docker/dockerfile:1
FROM docker.io/library/python@sha256:c5ba3deef00c7758561a0f03c26f44f10589263d40e732b8748e0d1f38f6dd89

WORKDIR /opt/native-release
COPY asset-map.json PAYLOADS-SHA256SUMS ./
COPY <<'PY' /opt/native-release/bootstrap.py
from hashlib import file_digest, sha256
from http.server import ThreadingHTTPServer
import importlib.util
import json
import os
from pathlib import Path
import sys
import tarfile
from tempfile import NamedTemporaryFile, TemporaryFile
from urllib.error import HTTPError
from urllib.parse import urljoin, urlsplit
from urllib.request import HTTPRedirectHandler, ProxyHandler, Request, build_opener

ROOT = Path(__file__).resolve().parent
BUNDLED = ROOT / "payloads"
DISK = Path("/var/native-release")
SECRETS = Path("/etc/secrets")
SERVICE = "srv-dc7mvks0916s73f0m840"
MAP_PIN = "7d27d3d34186c26d6e281a5fe3d8a7534536ef9b04ed49c75397b0aa7f3244d2"
OLD_MAP_PIN = "5ac9f1c1d5be3ea600e95932c1104c3a6f6bd9357ebf959812a70ac98cabb308"
LIST_PIN = "0026af747003646a250fe8d61c3c35f6bb0c775e95d5d9e2b9db82f5751c8985"
ARCHIVE = "https://github.com/barneywohl/homebrew-hbay/releases/download/native-downloads-render-input-261-20261202/native-downloads-render-input-261.tar"
ARCHIVE_PIN = "a7ee7e645a477e7f5d408458239d229b1bfb34646f96edf96177a5699f85c308"
ARCHIVE_BYTES = 585943040
GITHUB_HOSTS = {"github.com", "release-assets.githubusercontent.com", "objects.githubusercontent.com"}
OLD_SOURCE_PIN = "6f472c590bb8f253cc96df66d8f19b16d82339354bdd14ddf46a6de556327c8d"


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, *_):
        return None


def exact(path, expected):
    raw = path.read_bytes()
    if sha256(raw).hexdigest() != expected:
        raise ValueError(f"Unexpected immutable release input: {path.name}")
    return raw


def inputs():
    live = json.loads(exact(ROOT / "asset-map.json", MAP_PIN))
    assets = []
    for line in exact(ROOT / "PAYLOADS-SHA256SUMS", LIST_PIN).decode().splitlines():
        digest, size, key = line.split(" ", 2)
        size = int(size)
        if live.get(key) != {"sha256": digest, "size": size}:
            raise ValueError("Artifact list differs from its exact disk path")
        assets.append((digest, size, key))
    if len(live) != 261 or len({digest for digest, _, _ in assets}) != 22:
        raise ValueError("The deployment inventory differs")
    if len(assets) != 22 or sum(size for _, size, _ in assets) != 585921008:
        raise ValueError("The deployment byte inventory differs")
    return live, assets


def verified(path, digest, size):
    with os.fdopen(os.open(path, os.O_RDONLY | os.O_NOFOLLOW), "rb") as reader:
        if os.fstat(reader.fileno()).st_size != size or file_digest(reader, "sha256").hexdigest() != digest:
            raise ValueError("An existing content-addressed object differs")
    return True


def present(path, digest, size):
    try:
        return verified(path, digest, size)
    except FileNotFoundError:
        return False


def install(reader, destination, digest, size):
    partial = None
    try:
        with NamedTemporaryFile(dir=destination.parent, prefix=".native-stage-", delete=False) as writer:
            partial = Path(writer.name)
            checksum = sha256()
            count = 0
            while block := reader.read(1 << 20):
                count += len(block)
                if count > size:
                    raise ValueError("A release object exceeded its exact length")
                checksum.update(block)
                writer.write(block)
            if count != size or checksum.hexdigest() != digest:
                raise ValueError("A release object differs from the pinned bytes")
            writer.flush()
            os.fsync(writer.fileno())
        try:
            os.link(partial, destination)
        except FileExistsError:
            pass
        verified(destination, digest, size)
    finally:
        if partial:
            partial.unlink(missing_ok=True)


def github():
    opener = build_opener(ProxyHandler({}), NoRedirect())
    url = ARCHIVE
    for _ in range(4):
        parsed = urlsplit(url)
        if parsed.scheme != "https" or parsed.netloc not in GITHUB_HOSTS or parsed.fragment:
            break
        request = Request(url, headers={"Accept-Encoding": "identity", "Cache-Control": "no-cache"})
        try:
            return opener.open(request, timeout=90)
        except HTTPError as error:
            with error:
                location = error.headers.get("Location")
                if error.code not in (301, 302, 303, 307, 308) or not location:
                    raise ValueError(f"GitHub build archive returned HTTP {error.code}") from None
                url = urljoin(url, location)
        except OSError:
            raise ValueError("GitHub build archive could not be read") from None
    raise ValueError("GitHub build archive redirects left the exact host allowlist")


def download(archive):
    with github() as reader:
        length = reader.headers.get("Content-Length")
        chunked = reader.headers.get("Transfer-Encoding") == "chunked"
        if (reader.status != 200
            or reader.headers.get("Content-Encoding", "identity") != "identity"
            or (length != str(ARCHIVE_BYTES) and not (length is None and chunked))):
            raise ValueError("GitHub build archive response differs")
        digest = sha256()
        count = 0
        while block := reader.read(1 << 20):
            count += len(block)
            if count > ARCHIVE_BYTES:
                raise ValueError("GitHub build archive exceeded the exact length")
            digest.update(block)
            archive.write(block)
        if count != ARCHIVE_BYTES or digest.hexdigest() != ARCHIVE_PIN:
            raise ValueError("GitHub build archive differs from the exact SHA-256 or length")
        archive.seek(0)


def unpack(archive, assets):
    BUNDLED.mkdir(mode=0o700, exist_ok=True)
    expected = [(digest, size) for digest, size, _ in assets]
    with tarfile.open(fileobj=archive, mode="r:") as packed:
        members = packed.getmembers()
        if any(not member.isfile() for member in members):
            raise ValueError("Build archive contains a non-file entry")
        if [(member.name, member.size) for member in members] != expected:
            raise ValueError("Build archive member inventory differs")
        for member in members:
            with packed.extractfile(member) as reader:
                dest = BUNDLED / member.name
                if not present(dest, member.name, member.size):
                    install(reader, dest, member.name, member.size)


def build(assets):
    with TemporaryFile() as archive:
        download(archive)
        unpack(archive, assets)
    print(f"Verified {len(assets)} native files in the build layer", flush=True)


def hydrate(assets, disk, bundled):
    if {path.name for path in bundled.iterdir()} != {digest for digest, _, _ in assets}:
        raise ValueError("The image file inventory differs")
    for digest, size, _ in assets:
        verified(bundled / digest, digest, size)
        target = disk / digest
        if not present(target, digest, size):
            with (bundled / digest).open("rb") as reader:
                install(reader, target, digest, size)


def serve(live, assets):
    if os.environ.get("RENDER_SERVICE_ID") != SERVICE or not DISK.is_mount():
        raise ValueError("Wrong service or writable disk")
    old = json.loads(exact(SECRETS / "native-asset-map.json", OLD_MAP_PIN))
    if len(old) != 223 or any(live.get(key) != row for key, row in old.items()):
        raise ValueError("The release does not retain the exact 223-path baseline")
    if any(key in old for _, _, key in assets):
        raise ValueError("The image must only add new disk paths")
    stock = SECRETS / "native-release-origin.py"
    exact(stock, OLD_SOURCE_PIN)
    spec = importlib.util.spec_from_file_location("native_origin", stock)
    origin = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(origin)
    if origin.UPLOAD_DIGEST or origin.ASSETS != old or origin.DISK != DISK:
        raise ValueError("Unexpected stock upload configuration, map, or disk")
    hydrate(assets, DISK, BUNDLED)
    origin.ASSETS = live
    print(json.dumps({"verified": len(assets), "keys": len(live), "mapSha256": MAP_PIN}), flush=True)
    ThreadingHTTPServer(("0.0.0.0", 10000), origin.Download).serve_forever()


if __name__ == "__main__":
    os.umask(0o077)
    live, assets = inputs()
    if sys.argv[1:2] == ["--build"]:
        build(assets)
    else:
        serve(live, assets)
PY
RUN python -B ./bootstrap.py --build
ENTRYPOINT ["python", "-u", "/opt/native-release/bootstrap.py"]
CMD ["python", "-u", "/etc/secrets/native-release-origin.py"]
