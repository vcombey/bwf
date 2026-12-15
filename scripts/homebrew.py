"""Generate the tap formula from the four checked launcher artifacts."""
from hashlib import sha256
from pathlib import Path
import sys

folder = Path(sys.argv[1])
version = (folder/'cli-version').read_text().strip()
print(f'''class Bwf < Formula
  desc "Build and serve Bend web applications"
  homepage "https://github.com/vcombey/bwf"
  version "{version}"
  license "MIT"
''')
for os, system in [('macos','darwin'),('linux','linux')]:
    print(f'  on_{os} do')
    for cpu, arch in [('arm','arm64'),('intel','x64')]:
        name = f'bwf-{version}-{system}-{arch}'
        digest = sha256((folder/name).read_bytes()).hexdigest()
        print(f'''    on_{cpu} do
      url "https://github.com/vcombey/bwf/releases/download/cli-v{version}/{name}", using: :nounzip
      sha256 "{digest}"
    end''')
    print('  end\n')
print('''  def install
    bin.install Dir["bwf-*"].first => "bwf"
    chmod 0755, bin/"bwf"
  end

  test do
    assert_predicate bin/"bwf", :executable?
  end
end''')
