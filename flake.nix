{
  description = "Rnote handwriting and sketching application";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";

  outputs =
    { self, nixpkgs }:
    let
      inherit (nixpkgs) lib;
      version = (builtins.fromTOML (builtins.readFile ./Cargo.toml)).workspace.package.version;
      systems = lib.intersectLists lib.systems.flakeExposed lib.platforms.linux;
      forAllSystems = lib.genAttrs systems;
      nixpkgsFor = forAllSystems (system: nixpkgs.legacyPackages.${system});

      pname = "rnote";
      appId = "com.github.flxzt.rnote";

      rnotePackage =
        {
          lib,
          rustPlatform,
          pkg-config,
          cmake,
          meson,
          ninja,
          gettext,
          glib,
          gtk4,
          libadwaita,
          cairo,
          libxml2,
          librsvg,
          alsa-lib,
          appstream,
          desktop-file-utils,
          gsettings-desktop-schemas,
          wrapGAppsHook4,
          shared-mime-info,
        }:
        rustPlatform.buildRustPackage {
          inherit pname version;

          src = lib.cleanSource ./.;

          cargoLock = {
            lockFile = ./Cargo.lock;
            allowBuiltinFetchGit = true;
          };

          strictDeps = true;
          doCheck = true;
          phases = [
            "unpackPhase"
            "patchPhase"
            "configurePhase"
            "buildPhase"
            "installPhase"
            "checkPhase"
            "fixupPhase"
          ];

          nativeBuildInputs = [
            cmake
            desktop-file-utils
            gettext
            glib
            gtk4
            libxml2
            appstream
            meson
            ninja
            pkg-config
            rustPlatform.bindgenHook
            shared-mime-info
            wrapGAppsHook4
          ];

          buildInputs = [
            alsa-lib
            cairo
            glib
            gsettings-desktop-schemas
            gtk4
            libadwaita
            libxml2
            librsvg
            appstream
          ];

          configurePhase = ''
            runHook preConfigure
            meson setup \
              --prefix="$out" \
              --libdir=lib \
              -Dprofile=default \
              -Dcli=true \
              _mesonbuild
            mkdir -p _mesonbuild/cargo-home
            install -Dm644 "$NIX_BUILD_TOP/.cargo/config.toml" _mesonbuild/cargo-home/config.toml
            runHook postConfigure
          '';

          buildPhase = ''
            runHook preBuild
            meson compile -C _mesonbuild
            runHook postBuild
          '';

          installPhase = ''
            runHook preInstall

            meson install -C _mesonbuild

            # Make sure the application's GSettings schema is installed and compiled.
            # Meson normally does this, but install it explicitly to be robust.
            schema_dir="$out/share/glib-2.0/schemas"
            mkdir -p "$schema_dir"

            schema_file="_mesonbuild/crates/rnote-ui/data/${appId}.gschema.xml"
            if [ ! -f "$schema_file" ]; then
              schema_file="$(find _mesonbuild -name '${appId}.gschema.xml' -print -quit)"
            fi
            if [ -n "$schema_file" ] && [ -f "$schema_file" ]; then
              install -m644 "$schema_file" "$schema_dir/${appId}.gschema.xml"
            fi

            if [ -d "$schema_dir" ]; then
              glib-compile-schemas --strict "$schema_dir"
            fi

            update-mime-database "$out/share/mime"

            runHook postInstall
          '';

          # Install a self-contained desktop entry. Meson already generates
          # one, but its Exec line relies on `rnote` being in PATH. Point it
          # at the absolute store path so launchers can always start it.
          postInstall = ''
            desktop_file="$out/share/applications/${appId}.desktop"

            substituteInPlace "$desktop_file" \
              --replace-fail "Exec=rnote %f" "Exec=$out/bin/rnote %f"

            desktop-file-validate "$desktop_file"
          '';

          # Ensure the app's own GSettings schemas are visible to GLib at runtime.
          # `wrapGAppsHook4` wraps the binaries; contribute the schema directories
          # to `XDG_DATA_DIRS` explicitly so the app doesn't report
          # "Settings schema is not installed".
          preFixup = ''
            gappsWrapperArgs+=(
              --set-default XDG_DATA_DIRS /usr/local/share/:/usr/share/
              --prefix XDG_DATA_DIRS : "$out/share"
              --prefix XDG_DATA_DIRS : "$out/share/glib-2.0"
              --prefix XDG_DATA_DIRS : "$out/share/gsettings-schemas/${pname}-${version}"
              --prefix XDG_DATA_DIRS : "${gtk4}/share/gsettings-schemas/${gtk4.name}"
              --prefix XDG_DATA_DIRS : "${gsettings-desktop-schemas}/share/gsettings-schemas/${gsettings-desktop-schemas.name}"
              --set GDK_PIXBUF_MODULE_FILE "${librsvg}/lib/gdk-pixbuf-2.0/2.10.0/loaders.cache"
            )
          '';

          checkPhase = ''
            runHook preCheck
            # Ensure the directory expected by Meson's GSettings test exists.
            mkdir -p "$out/share/glib-2.0/schemas"
            meson test --no-rebuild --print-errorlogs -C _mesonbuild
            runHook postCheck
          '';

          meta = {
            description = "Sketch and take handwritten notes";
            homepage = "https://rnote.flxzt.net";
            license = lib.licenses.gpl3Plus;
            mainProgram = "rnote";
            platforms = lib.platforms.linux;
          };
        };
    in
    {
      packages = forAllSystems (system: {
        rnote = nixpkgsFor.${system}.callPackage rnotePackage { };
        default = self.packages.${system}.rnote;
      });

      checks = forAllSystems (system: {
        inherit (self.packages.${system}) rnote;
      });

      devShells = forAllSystems (system: {
        default = nixpkgsFor.${system}.mkShell {
          packages = with nixpkgsFor.${system}; [
            cargo
            clippy
            meson
            ninja
            rustc
            rustfmt
          ];
          nativeBuildInputs = with nixpkgsFor.${system}; [
            cmake
            gettext
            glib
            gtk4
            libxml2
            meson
            ninja
            appstream
            desktop-file-utils
            pkg-config
            rustPlatform.bindgenHook
            wrapGAppsHook4
          ];
          buildInputs = with nixpkgsFor.${system}; [
            alsa-lib
            cairo
            glib
            gtk4
            libadwaita
            librsvg
          ];
        };
      });

      formatter = forAllSystems (system: nixpkgsFor.${system}.nixfmt-rfc-style);

      overlays.default = final: _: {
        rnote = final.callPackage rnotePackage { };
      };
    };
}
