{
  description = "Comfy Desktop AppImage packaged for NixOS with a Bubblewrap home-directory allowlist";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs = { self, nixpkgs }:
    let
      systems = [ "x86_64-linux" ];
      forAllSystems = nixpkgs.lib.genAttrs systems;

      pkgsFor = system: import nixpkgs {
        inherit system;
      };
    in
    {
      packages = forAllSystems (system:
        let
          pkgs = pkgsFor system;
          comfyDesktop = import ./pkgs/comfy-desktop.nix {
            inherit pkgs;
          };
        in
        {
          default = comfyDesktop;
          comfy-desktop = comfyDesktop;
        }
      );

      apps = forAllSystems (system:
        let
          package = self.packages.${system}.comfy-desktop;
          app = {
            type = "app";
            program = "${package}/bin/comfy-desktop";
          };
        in
        {
          default = app;
          comfy-desktop = app;
        }
      );

      checks = forAllSystems (system: {
        package = self.packages.${system}.comfy-desktop;
      });

      formatter = forAllSystems (system: (pkgsFor system).nixfmt);

      overlays.default = final: _prev: {
        comfy-desktop = import ./pkgs/comfy-desktop.nix {
          pkgs = final;
        };
      };

      nixosModules.default = { config, pkgs, lib, ... }: let
        cfg = config.programs.comfy-desktop;
      in {
        options.programs.comfy-desktop.enable = lib.mkEnableOption "Comfy Desktop";

        config = lib.mkIf cfg.enable {
          assertions = [{
            assertion = pkgs.stdenv.hostPlatform.system == "x86_64-linux";
            message = "Comfy Desktop is only available on x86_64-linux.";
          }];
          environment.systemPackages = [ self.packages.x86_64-linux.comfy-desktop ];
        };
      };
    };
}
