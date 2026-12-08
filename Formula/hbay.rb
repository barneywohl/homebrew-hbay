# frozen_string_literal: true

require "digest"
require "json"
require "openssl"

# Reviewed source for Formula/hbay.rb in the separately managed public tap.
class Hbay < Formula
  desc "Hugging Bay CLI for finding and verifying local model files"
  homepage "https://huggingbay.xyz"
  version "0.2.15"
  license "MIT"

  RELEASE = "https://github.com/barneywohl/homebrew-hbay/releases/download/hbay-0.2.15-native-9dc5d2a57-20261206"
  SIGNING_KEY = <<~PEM
    -----BEGIN PUBLIC KEY-----
    MCowBQYDK2VwAyEAxya0cy90VAZE6SQXpTFoGQ/IuRYIkZ+vfzeTZPJHex8=
    -----END PUBLIC KEY-----
  PEM

  on_macos do
    depends_on arch: :arm64
    url "#{RELEASE}/hbay-macos-arm64.tar.gz"
    sha256 "9cbcc7e3e92e01826d82b6e3b6f9ca30dc5b6ccffb2a74058c1bda38e877408b"
  end

  on_linux do
    on_arm do
      url "#{RELEASE}/hbay-linux-aarch64.tar.gz"
      sha256 "e5a3b8af218dceb5982182eaa76e407cef147d8edb46e1a91d39555839c1147f"
    end

    on_intel do
      url "#{RELEASE}/hbay-linux-x86_64.tar.gz"
      sha256 "8a0ed0f705aeb7f8e8b8bb9645abd72737c1edfdbf1ca227a21699f4a285b382"
    end
  end

  resource "checksums" do
    url "#{RELEASE}/SHA256SUMS"
    sha256 "949e8a47558e78d8b544b856ae9ed0d2ed677a3d08f2338c9cc62522cea178a5"
  end

  resource "checksum-signature" do
    url "#{RELEASE}/SHA256SUMS.sig"
    sha256 "f64ca8206ff5d136bd9427ac66f61ee2cb15e0f37538872423d636a7ce7fd73e"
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
    assert_equal "9dc5d2a577b2dc132be3110f4a812b24f3a87738", identity.fetch("gitSha")
  end
end
