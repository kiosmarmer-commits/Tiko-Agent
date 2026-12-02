# Nix flake untuk Tiko-Agent (plugin Hermes-parity: deployment).
#
# CATATAN JUJUR: file ini ditulis mengikuti pola build resmi repo
# (melos-style workspace pub + `dart compile exe`, lihat install.sh) tetapi
# TIDAK terverifikasi di sandbox penulis (nix tidak tersedia). Jalankan
# `nix build` / `nix develop` untuk memverifikasi; laporkan deviasi ke CI.
#
# Paket yang dibangun: tiko, agentd, agent_cli — sama seperti install.sh.
{
  description = "Tiko-Agent: autonomous AI agent in Dart (Hermes-inspired)";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-24.11";
    flake-utils.url = "github:numtide/flake-utils";
  };

  outputs = { self, nixpkgs, flake-utils }:
    flake-utils.lib.eachDefaultSystem (system:
      let
        pkgs = import nixpkgs { inherit system; };
        dart = pkgs.dart;
        pname = "tiko-agent";
        version = "0.1.0";

        buildTikoBinary = { name, entrypoint }:
          pkgs.stdenv.mkDerivation {
            inherit pname version name;
            src = self;
            nativeBuildInputs = [ dart ];
            buildPhase = ''
              export HOME=$TMPDIR
              dart pub get --enforce-lockfile
              dart compile exe ${entrypoint} -o out/${name}
            '';
            installPhase = ''
              mkdir -p $out/bin
              cp out/${name} $out/bin/${name}
            '';
          };

        tiko = buildTikoBinary {
          name = "tiko";
          entrypoint = "apps/tiko/bin/tiko.dart";
        };
        agentd = buildTikoBinary {
          name = "agentd";
          entrypoint = "apps/agentd/bin/agentd.dart";
        };
        agent_cli = buildTikoBinary {
          name = "agent_cli";
          entrypoint = "apps/agent_cli/bin/agent_cli.dart";
        };
      in
      {
        packages = {
          inherit tiko agentd agent_cli;
          default = tiko;
        };

        devShells.default = pkgs.mkShell {
          buildInputs = [
            dart
            pkgs.git
            pkgs.python3
            pkgs.sqlite
          ];
        };

        checks.default = tiko;
      });
}
