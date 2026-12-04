{pkgs, astal, system}: let 
    pname = "kappashell";
    version = "0.1.0";
in pkgs.stdenv.mkDerivation { 
    inherit pname version;

    src = ./..;

    nativeBuildInputs = with pkgs; [
        meson
        ninja
        pkg-config
        vala
        gobject-introspection
        cmake
        libyaml
        wrapGAppsHook4
        wayland-scanner
    ] ++ [
        (import ./wl-vapi-gen.nix {inherit pkgs;})
    ]; 

    buildInputs = let 
        astalDeps = with astal.packages.${system}; [
            astal4
            apps
            io
            battery
            greet
            wireplumber 
            network 
            mpris 
            powerprofiles 
            tray 
            bluetooth
            (hyprland.overrideAttrs (old: {
                patches = (old.patches or []) ++ [./patches/astal-hyprland-special-workspace-id.patch];
            }))
            wl
        ];
        deps = with pkgs; [
            libadwaita
            networkmanager
            json-glib
            libgee
            adwaita-icon-theme
            librsvg
            wayland
        ];
    in 
        astalDeps ++ deps;
        
    preFixup = ''
        glib-compile-schemas --strict \
            "$out/share/gsettings-schemas/${pname}-${version}/glib-2.0/schemas"
    '';
}
