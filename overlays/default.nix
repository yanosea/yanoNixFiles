# overlays
inputs: [
  # modules
  ## rust
  (
    _: super:
    let
      pkgs = inputs.fenix.inputs.nixpkgs.legacyPackages.${super.stdenv.hostPlatform.system};
    in
    inputs.fenix.overlays.default pkgs pkgs
  )
  # packages
  ## claude-history
  (
    _final: prev:
    let
      # release archives pinned as non-flake inputs; hashes tracked in flake.lock
      srcs = {
        aarch64-darwin = inputs.claude-history-darwin;
        x86_64-linux = inputs.claude-history-linux;
      };
      system = prev.stdenv.hostPlatform.system;
    in
    prev.lib.optionalAttrs (srcs ? ${system}) {
      claude-history = prev.stdenv.mkDerivation {
        pname = "claude-history";
        version = "0.1.76";
        src = srcs.${system};
        nativeBuildInputs = [
          prev.makeWrapper
        ]
        ++ prev.lib.optionals prev.stdenv.hostPlatform.isLinux [
          prev.autoPatchelfHook
        ];
        buildInputs = prev.lib.optionals prev.stdenv.hostPlatform.isLinux [
          prev.stdenv.cc.cc.lib
        ];
        dontConfigure = true;
        dontBuild = true;
        # prebuilt binary; stripping would break the vendored runtime
        dontStrip = true;
        # semantic search loads onnxruntime from lib/ next to the running
        # executable, so keep the pair together and wrap instead of linking
        installPhase = ''
          runHook preInstall
          mkdir -p $out/bin $out/libexec/claude-history $out/share/claude-history
          install -m555 claude-history $out/libexec/claude-history/claude-history
          cp -RP lib $out/libexec/claude-history/lib
          makeWrapper $out/libexec/claude-history/claude-history $out/bin/claude-history
          cp -r ${inputs.claude-history-src}/skills $out/share/claude-history/skills
          runHook postInstall
        '';
        meta = {
          description = "Fuzzy-search Claude Code conversation history from the terminal";
          homepage = "https://github.com/raine/claude-history";
          license = prev.lib.licenses.mit;
          mainProgram = "claude-history";
          platforms = [
            "aarch64-darwin"
            "x86_64-linux"
          ];
        };
      };
    }
  )
  ## browse
  (
    _final: prev:
    let
      # version and hashes from https://anoma.ly/release/browse/cli/stable.json;
      # copy each target's url as is: the macos-arm64 key names a darwin-arm64 file
      # the extension updates on its own, so an older cli can skew the protocol
      srcs = {
        aarch64-darwin = prev.fetchurl {
          url = "https://anoma.ly/release/browse/files/d63b30d9b89d05070a3310d2d80435e06ab9cc35216b801acc68f969e14202bf/opencode-browse-darwin-arm64-0.1.5.tgz";
          hash = "sha256-1jsw2bidBQcKMxDS2AQ14Gq5zDUha4AazGj5aeFCAr8=";
        };
        x86_64-linux = prev.fetchurl {
          # baseline: no avx2, so one binary covers every x86_64 host
          url = "https://anoma.ly/release/browse/files/68144894a5fe297adca48ec8796fc76bc8047f0b07193babeb71fe5266fc3c22/opencode-browse-linux-x64-baseline-0.1.5.tgz";
          hash = "sha256-aBRIlKX+KXrcpI7IeW/Ha8gEfwsHGTur63H+Umb8PCI=";
        };
      };
      system = prev.stdenv.hostPlatform.system;
    in
    prev.lib.optionalAttrs (srcs ? ${system}) {
      browse = prev.stdenv.mkDerivation {
        pname = "browse";
        version = "0.1.5";
        src = srcs.${system};
        sourceRoot = "package";
        nativeBuildInputs = [
          prev.makeWrapper
        ]
        ++ prev.lib.optionals prev.stdenv.hostPlatform.isLinux [
          prev.autoPatchelfHook
        ];
        buildInputs = prev.lib.optionals prev.stdenv.hostPlatform.isLinux [
          prev.stdenv.cc.cc.lib
        ];
        dontConfigure = true;
        dontBuild = true;
        # prebuilt binary
        dontStrip = true;
        # the relay restarts itself from current_exe, so keep the real binary
        # in libexec and turn off the update a store path cannot take
        installPhase = ''
          runHook preInstall
          mkdir -p $out/bin $out/libexec/browse
          install -m555 bin/browse $out/libexec/browse/browse
          makeWrapper $out/libexec/browse/browse $out/bin/browse --set-default OPENCODE_BROWSER_AUTO_UPDATE off
          runHook postInstall
        '';
        meta = {
          description = "The browse browser relay and mcp server for opencode";
          homepage = "https://github.com/anomalyco/browse";
          license = prev.lib.licenses.mit;
          mainProgram = "browse";
          platforms = [
            "aarch64-darwin"
            "x86_64-linux"
          ];
        };
      };
    }
  )
  ## deja-vu
  (_final: prev: {
    # stdlib only with cgo off, so a source build covers every platform
    deja-vu = prev.buildGoModule {
      pname = "deja-vu";
      version = "0.22.1";
      src = inputs.deja-vu;
      vendorHash = null;
      subPackages = [ "cmd/deja" ];
      env = {
        CGO_ENABLED = "0";
      };
      # the suite wires every agent it finds into a scratch home and still
      # fails on the linux builders; homebrew-core skips it too, so check
      # the built binary instead
      doCheck = false;
      doInstallCheck = true;
      nativeInstallCheckInputs = [ prev.versionCheckHook ];
      ldflags = [
        "-s"
        "-w"
        "-X main.version=0.22.1"
      ];
      meta = {
        description = "Local searchable memory over the session histories of coding agents";
        homepage = "https://github.com/vshulcz/deja-vu";
        license = prev.lib.licenses.mit;
        mainProgram = "deja";
      };
    };
  })
  ## aivisspeech-engine
  (
    _final: prev:
    prev.lib.optionalAttrs (prev.stdenv.hostPlatform.system == "aarch64-darwin") {
      aivisspeech-engine = prev.stdenv.mkDerivation rec {
        pname = "aivisspeech-engine";
        version = "1.2.0";
        # the release ships a single-volume 7z, which fetchzip cannot open
        src = prev.fetchurl {
          url = "https://github.com/Aivis-Project/AivisSpeech-Engine/releases/download/${version}/AivisSpeech-Engine-macOS-arm64-${version}.7z.001";
          hash = "sha256-WBp/NK+yxTQ/+LJ9bYiFkIM3WGhgdlfelfrVBpORhd8=";
        };
        nativeBuildInputs = [
          prev._7zz
          prev.makeWrapper
        ];
        unpackPhase = ''
          runHook preUnpack
          7zz x -y $src
          runHook postUnpack
        '';
        sourceRoot = "macOS-arm64";
        dontConfigure = true;
        dontBuild = true;
        # prebuilt pyinstaller bundle; stripping would break the vendored runtime
        dontStrip = true;
        # the engine resolves its resources next to `sys.executable`, so the
        # bundle stays whole and bin/ gets a wrapper rather than a symlink
        installPhase = ''
          runHook preInstall
          mkdir -p $out/bin $out/opt
          cp -R . $out/opt/aivisspeech-engine
          makeWrapper $out/opt/aivisspeech-engine/run $out/bin/aivisspeech-engine
          runHook postInstall
        '';
        meta = {
          description = "Style-Bert-VITS2 based Japanese text to speech engine";
          homepage = "https://github.com/Aivis-Project/AivisSpeech-Engine";
          license = prev.lib.licenses.lgpl3Only;
          mainProgram = "aivisspeech-engine";
          platforms = [ "aarch64-darwin" ];
        };
      };
    }
  )
  ## comfyui
  (
    _final: prev:
    let
      buildFHSUserEnv = prev.buildFHSUserEnv or prev.buildFHSEnv;
    in
    {
      comfyui = buildFHSUserEnv {
        name = "comfyui";
        targetPkgs =
          pkgs:
          (with pkgs; [
            cudaPackages.cudatoolkit
            cudaPackages.cudnn
            gcc
            git
            git-lfs
            glib
            gnumake
            gtk3
            libGL
            libGLU
            linuxPackages.nvidia_x11
            pkg-config
            python312
            python312Packages.pip
            python312Packages.virtualenv
            stdenv.cc.cc.lib
            wget
            zlib
          ]);
        profile = ''
          export COMFYUI_ROOT="$HOME/.local/share/comfyui"
        '';
        runScript = "${prev.bash}/bin/bash";
        meta = with prev.lib; {
          description = "ComfyUI in FHS environment";
          homepage = "https://github.com/comfyanonymous/ComfyUI";
          license = licenses.gpl3;
          platforms = platforms.linux;
        };
      };
    }
  )
  ## llm-agents
  (
    _final: prev:
    let
      llm-agents = inputs.llm-agents.packages.${prev.stdenv.hostPlatform.system};
    in
    {
      inherit (llm-agents) agentsview;
      inherit (llm-agents) chatgpt;
      inherit (llm-agents) claude-code;
      inherit (llm-agents) claude-desktop;
      inherit (llm-agents) codex;
      inherit (llm-agents) dsh;
      # dsh-code, a community tui on the dsh runtime it pins (the same release
      # as llm-agents' dsh), built the way llm-agents builds dsh: the npm
      # tarball ships npm-shrinkwrap.json, used as the lockfile, and the dsh
      # packages inside get the same fixes for nixpkgs' node and NixOS
      dsh-code = prev.buildNpmPackage rec {
        pname = "dsh-code";
        version = "0.2.2";
        src = prev.runCommand "dsh-code-source" { nativeBuildInputs = [ prev.jq ]; } ''
          mkdir -p $out
          tar -xzf ${
            prev.fetchurl {
              url = "https://registry.npmjs.org/@tsingwill/dsh-code/-/dsh-code-${version}.tgz";
              hash = "sha256-/VjXVvkArNhizj8v8GbgNGeA1ECEyme6bPCnVjOEvCg=";
            }
          } -C $out --strip-components=1
          jq 'del(.devDependencies)' $out/package.json > $out/package.json.tmp
          mv $out/package.json.tmp $out/package.json
          cp $out/npm-shrinkwrap.json $out/package-lock.json
        '';
        npmDepsFetcherVersion = 2;
        npmDepsHash = "sha256-l8Ve4o1fnUuF5ra012xVNw159KJojnmRCJOv9Le2U0w=";
        npmFlags = [ "--omit=dev" ];
        dontNpmBuild = true;
        nativeBuildInputs = [ prev.makeWrapper ];
        postInstall = ''
          dsh=$out/lib/node_modules/@tsingwill/dsh-code/node_modules/@deepseek-ai
          substituteInPlace $dsh/dsh-terminal-bash/lib/index.js \
            --replace-fail '"/bin/bash"' '"${prev.lib.getExe prev.bashInteractive}"'
          for f in index.js worker/profile-resolution-bootstrap.js; do
            substituteInPlace $dsh/dsh-app-boot/lib/$f \
              --replace-fail 'createRequire(import.meta.url)("node-addon-require-builtin")' \
              '{ requireBuiltin: createRequire(import.meta.url) }'
          done
          substituteInPlace $dsh/dsh-experimental-inspector/lib/index.js \
            --replace-fail 'execArgv: []' 'execArgv: ["--expose-internals"]'
          # the launcher runs the dsh runtime in a child node of its own
          substituteInPlace $out/lib/node_modules/@tsingwill/dsh-code/lib/cli/delegate.js \
            --replace-fail '[bin, ...dshArgs]' '["--expose-internals", bin, ...dshArgs]'
          rm $out/bin/dsh-code
          makeWrapper ${prev.lib.getExe prev.nodejs} $out/bin/dsh-code \
            --argv0 dsh-code \
            --add-flags "--expose-internals" \
            --add-flags "$out/lib/node_modules/@tsingwill/dsh-code/lib/bin.js"
        '';
        meta = {
          description = "DeepSeek Harness terminal coding agent";
          homepage = "https://github.com/guoxiucai/dsh-code";
          license = prev.lib.licenses.mit;
          mainProgram = "dsh-code";
          platforms = [
            "aarch64-darwin"
            "x86_64-linux"
          ];
        };
      };
      grok-build = llm-agents.grok;
      # opencode 2; llm-agents names the binary opencode2 so it can sit beside
      # v1, and nothing here keeps v1. the shell exports api keys for other
      # tools; dropped here, opencode (and the service it spawns) stays on the
      # subscription logins instead of billing the api. opencode is the main cli,
      # so its fallbacks to the claude code CLAUDE.md and .claude/skills are off
      opencode =
        prev.runCommand "opencode-${llm-agents.opencode2.version}"
          {
            nativeBuildInputs = [ prev.makeWrapper ];
            inherit (llm-agents.opencode2) version;
          }
          ''
            makeWrapper ${llm-agents.opencode2}/bin/opencode2 $out/bin/opencode \
              --unset ANTHROPIC_API_KEY \
              --unset ANTHROPIC_AUTH_TOKEN \
              --unset ANTHROPIC_BASE_URL \
              --unset OPENAI_API_KEY \
              --unset OPENAI_BASE_URL \
              --set OPENCODE_DISABLE_CLAUDE_CODE 1
          '';
      inherit (llm-agents) opencode2-desktop;
    }
  )
  ## invokeai
  (
    _final: prev:
    let
      buildFHSUserEnv = prev.buildFHSUserEnv or prev.buildFHSEnv;
    in
    {
      invokeai = buildFHSUserEnv {
        name = "invokeai";
        targetPkgs =
          pkgs:
          (with pkgs; [
            alsa-lib
            gcc
            glib
            gnumake
            gtk3
            libGL
            libGLU
            opencv4
            pkg-config
            python312
            python312Packages.pip
            python312Packages.virtualenv
            stdenv.cc.cc.lib
            libx11
            libxext
            libxrender
            zlib
          ]);
        profile = ''
          export INVOKEAI_ROOT="$HOME/.local/share/invokeai"
        '';
        runScript = "${prev.bash}/bin/bash";
        meta = with prev.lib; {
          description = "InvokeAI";
          homepage = "https://invoke-ai.github.io/InvokeAI";
          license = licenses.mit;
          platforms = platforms.linux;
        };
      };
    }
  )
  ## openclaw
  # the home-manager module reads pkgs.openclawPackages, so take the whole overlay
  inputs.openclaw.overlays.default
]
