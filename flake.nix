{
  description = "nix configuration of yanosea";
  # flake inputs must be a literal attrset: nix rejects an imported thunk
  inputs = {
    # linked for the clis that cannot install them as plugins, at the release tags the pinned plugins ship
    agent-skills = {
      url = "github:addyosmani/agent-skills/0.6.13";
      flake = false;
    };
    caveman = {
      url = "github:JuliusBrussee/caveman/v4.0.1";
      flake = false;
    };
    # prebuilt: its semantic search bundles onnxruntime, which cargo fetches at build time
    claude-history-darwin = {
      url = "https://github.com/raine/claude-history/releases/download/v0.1.76/claude-history-darwin-arm64.tar.gz";
      flake = false;
    };
    claude-history-linux = {
      url = "https://github.com/raine/claude-history/releases/download/v0.1.76/claude-history-linux-amd64.tar.gz";
      flake = false;
    };
    # the companion skill, at the same tag as the binaries
    claude-history-src = {
      url = "github:raine/claude-history/v0.1.76";
      flake = false;
    };
    # pstack (cursor/plugins has no release tags)
    cursor-plugins = {
      url = "github:cursor/plugins/4d5593ed7f5d978ab643800443aad3d8c131d289";
      flake = false;
    };
    darwin = {
      url = "github:nix-darwin/nix-darwin/master";
      inputs = {
        nixpkgs = {
          follows = "nixpkgs";
        };
      };
    };
    # source; nixpkgs `deja` is an unrelated zsh tool
    deja-vu = {
      url = "github:vshulcz/deja-vu/v0.22.1";
      flake = false;
    };
    # determinate (nix-darwin module for Determinate Nix)
    # no nixpkgs follows: upstream advises against it (FlakeHub Cache misses)
    determinate = {
      url = "https://flakehub.com/f/DeterminateSystems/determinate/3";
    };
    ecc = {
      url = "github:affaan-m/ECC/v2.2.3";
      flake = false;
    };
    # rust toolchain
    fenix = {
      url = "github:nix-community/fenix/main";
      inputs = {
        nixpkgs = {
          follows = "nixpkgs";
        };
      };
    };
    home-manager = {
      url = "github:nix-community/home-manager/master";
      inputs = {
        nixpkgs = {
          follows = "nixpkgs";
        };
      };
    };
    # a research skill every agent cli reads
    imozuru = {
      url = "github:MaryCache/imozuru";
      flake = false;
    };
    lanzaboote = {
      url = "github:nix-community/lanzaboote/master";
      inputs = {
        nixpkgs = {
          follows = "nixpkgs";
        };
      };
    };
    # llm-agents (claude-code, codex, grok)
    # no nixpkgs follows: it would miss the numtide binary cache
    llm-agents = {
      url = "github:numtide/llm-agents.nix";
    };
    # the fcitx5 addon is built against this repo's fcitx5; the core stays prebuilt
    nix-meltype = {
      url = "github:aster-void/nix-meltype";
      inputs = {
        nixpkgs = {
          follows = "nixpkgs";
        };
      };
    };
    nixos-hardware = {
      url = "github:NixOS/nixos-hardware/master";
      inputs = {
        nixpkgs = {
          follows = "nixpkgs";
        };
      };
    };
    nixos-wsl = {
      url = "github:nix-community/NixOS-WSL/main";
      inputs = {
        nixpkgs = {
          follows = "nixpkgs";
        };
      };
    };
    nixpkgs = {
      url = "github:nixos/nixpkgs/nixos-unstable";
    };
    openclaw = {
      url = "github:openclaw/nix-openclaw";
      inputs = {
        home-manager = {
          follows = "home-manager";
        };
        nix-openclaw-tools = {
          inputs = {
            nixpkgs = {
              follows = "nixpkgs";
            };
          };
        };
        nixpkgs = {
          follows = "nixpkgs";
        };
      };
    };
    ponytail = {
      url = "github:DietrichGebert/ponytail/v5.3.2";
      flake = false;
    };
    # the reverse-engineering skill, at the tag of the pinned mcp server
    rea = {
      url = "github:morluto/rea/rea-agents-6.7.0";
      flake = false;
    };
    sops-nix = {
      url = "github:Mic92/sops-nix/master";
      inputs = {
        nixpkgs = {
          follows = "nixpkgs";
        };
      };
    };
    superpowers = {
      url = "github:obra/superpowers/v7.0.0";
      flake = false;
    };
    taste-skill = {
      url = "github:Leonxlnx/taste-skill/v2.1.2";
      flake = false;
    };
    treefmt-nix = {
      url = "github:numtide/treefmt-nix/main";
      inputs = {
        nixpkgs = {
          follows = "nixpkgs";
        };
      };
    };
    ui-ux-pro-max = {
      url = "github:nextlevelbuilder/ui-ux-pro-max-skill/v2.15.0";
      flake = false;
    };
    # the skill every agent cli reads; claude installs it as a plugin
    yomiyasu = {
      url = "github:nanaism/yomiyasu";
      flake = false;
    };
  };
  outputs =
    inputs:
    let
      # import outputs configurations
      outputs = import ./outputs inputs;
    in
    {
      # apps
      inherit (outputs) apps;
      # darwin
      darwinConfigurations = outputs.darwin;
      # formatter
      inherit (outputs) formatter;
      # home-manager
      homeConfigurations = outputs.home-manager;
      # nixos
      nixosConfigurations = outputs.nixos;
    };
}
