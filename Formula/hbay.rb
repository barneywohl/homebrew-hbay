# frozen_string_literal: true

require "digest"
require "json"
require "openssl"

# Reviewed source for Formula/hbay.rb in the separately managed public tap.
class Hbay < Formula
  desc "Hugging Bay CLI for finding and verifying local model files"
  homepage "https://huggingbay.xyz"
  version "0.2.14"
  license "MIT"

  RELEASE = "https://github.com/barneywohl/homebrew-hbay/releases/download/hbay-0.2.14-native-507848ee5-20261203"
  SIGNING_KEY = <<~PEM
    -----BEGIN PUBLIC KEY-----
    MCowBQYDK2VwAyEAxya0cy90VAZE6SQXpTFoGQ/IuRYIkZ+vfzeTZPJHex8=
    -----END PUBLIC KEY-----
  PEM

  on_macos do
    depends_on arch: :arm64
    url "#{RELEASE}/hbay-macos-arm64.tar.gz"
    sha256 "7922e373b8f8ba1acb7a60c225ff2da4ad7dac70048b87577be953ff12620e47"
  end

  on_linux do
    on_arm do
      url "#{RELEASE}/hbay-linux-aarch64.tar.gz"
      sha256 "c72b124161523ca1dd36ef5eb2064eff5a5f261aaea63c761cc4f55235b7021b"
    end

    on_intel do
      url "#{RELEASE}/hbay-linux-x86_64.tar.gz"
      sha256 "eb745146c4285218acad0233497c0e0e01972ab9dfbd095b53dbc64b3a2b8d8a"
    end
  end

  resource "checksums" do
    url "#{RELEASE}/SHA256SUMS"
    sha256 "48cb55a8b3268e5508d5f1b7212af51c47825b74c4105cae162d46ab8eec5a3b"
  end

  resource "checksum-signature" do
    url "#{RELEASE}/SHA256SUMS.sig"
    sha256 "72e97f283e79531e29511b6b7c76b468068a123bc960fcb36223b19290264a79"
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
    assert_equal "507848ee5c79b48a100c4350ee9fe4d5e02773dd", identity.fetch("gitSha")
  end
end
