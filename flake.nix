{
  description = "bevel: Blender-style widgets for siv";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs = { self, nixpkgs }:
    let
      systems = [ "x86_64-linux" "aarch64-linux" ];
      forAll = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
    in
    {
      devShells = forAll (pkgs:
        let
          # siv links these from the system and opens the Vulkan loader at
          # run time; `zig build` fetches and builds everything else.
          libs = with pkgs; [ wayland libxkbcommon fontconfig vulkan-loader ];
        in
        {
          default = pkgs.mkShell {
            packages = [ pkgs.zig_0_17 pkgs.pkg-config pkgs.wayland-scanner ];
            buildInputs = libs ++ [ pkgs.vulkan-headers pkgs.wayland-protocols ];
            LD_LIBRARY_PATH = "${pkgs.lib.makeLibraryPath libs}:/run/opengl-driver/lib";
          };
        });
    };
}
