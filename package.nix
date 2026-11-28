# callPackage-style, so `.override { buildGoModule = …; }` swaps the Go.
{ lib, buildGoModule }:
buildGoModule {
  pname = "ghdl";
  version = "0-unstable-2026-12-01";
  src = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.unions [
      ./go.mod
      ./go.sum
      (lib.fileset.fileFilter (f: f.hasExt "go") ./.)
      # db/db.go embeds it via //go:embed.
      ./db/schema.sql
    ];
  };
  vendorHash = (lib.importJSON ./flakehashes.json).vendor.sri;
  subPackages = [ "cmd/ghdl" ];
  meta.mainProgram = "ghdl";
}
