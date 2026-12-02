# frozen_string_literal: true

require "digest"
require "json"
require "openssl"

# Reviewed source for Formula/hbay.rb in the separately managed public tap.
class Hbay < Formula
  desc "Hugging Bay CLI for finding and verifying local model files"
  homepage "https://huggingbay.xyz"
  version "0.2.12"
  license "MIT"

  RELEASE = "https://github.com/barneywohl/homebrew-hbay/releases/download/hbay-0.2.12-native-812978e42-20261201"
  SIGNING_KEY = <<~PEM
    -----BEGIN PUBLIC KEY-----
    MCowBQYDK2VwAyEAxya0cy90VAZE6SQXpTFoGQ/IuRYIkZ+vfzeTZPJHex8=
    -----END PUBLIC KEY-----
  PEM

  on_macos do
    depends_on arch: :arm64
    url "#{RELEASE}/hbay-macos-arm64.tar.gz"
    sha256 "2e646b8056e958ea10c11f5e82fbd622e450c38acf4f3b2ea00e6070ec398781"
  end

  on_linux do
    on_arm do
      url "#{RELEASE}/hbay-linux-aarch64.tar.gz"
      sha256 "c039af6a86702523e41be058f9c7e558bd52d5939a19fcd6586ec59359e9b13f"
    end

    on_intel do
      url "#{RELEASE}/hbay-linux-x86_64.tar.gz"
      sha256 "8eb017a32d628e481fc69e62f98840838bd75e0c9744fa90bfc1c1907f178c72"
    end
  end

  resource "checksums" do
    url "#{RELEASE}/SHA256SUMS"
    sha256 "567b0f10e28f23dfcc20fc9886df0a6e57681de4fa28140e9ea741fa7907d7b7"
  end

  resource "checksum-signature" do
    url "#{RELEASE}/SHA256SUMS.sig"
    sha256 "f112cf0b57c84967dbee20b2f29f5bcd26c90bcd3dc4a9b1a4df1336ad7d54ec"
  end

  def install
    # Homebrew fetches these resources before entering the install sandbox.
    checksum_resource = resource("checksums")
    signature_resource = resource("checksum-signature")
    checksum_file = checksum_resource.cached_download
    signature_file = signature_resource.cached_download
    checksum_resource.verify_download_integrity(checksum_file)
    signature_resource.verify_download_integrity(signature_file)
    checksums = checksum_file.binread
    signature = signature_file.binread
    key = OpenSSL::PKey.read(SIGNING_KEY)
    odie "Invalid hbay release signature" unless key.verify(nil, signature, checksums)

    archive_name = File.basename(stable.url)
    digest = Digest::SHA256.file(cached_download).hexdigest
    record = checksums.lines.find { |line| line.split.last == archive_name }
    odie "hbay archive does not match signed release checksums" unless record&.split == [digest, archive_name]

    bin.install "hbay"
  end

  test do
    identity = JSON.parse(shell_output("#{bin}/hbay --version"))
    assert_equal "hbay", identity.fetch("name")
    assert_equal version.to_s, identity.fetch("packageVersion")
    assert_equal "812978e42bc7f29a6717502cc8ede17aa34b0624", identity.fetch("gitSha")
  end
end
