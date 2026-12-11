{ config, lib, pkgs, ... }:
let
  # Directories the Amp runner serves. It starts in the first one that exists,
  # which is the default for new threads, and adds the rest once it's listening.
  # Missing ones are skipped, so hosts without /opt/ngrok still get a runner.
  ampRunnerDirs = [ "/opt/ngrok" "${config.home.homeDirectory}/.dotfiles" ];
  amp-runner = pkgs.writeShellApplication {
    name = "amp-runner";
    runtimeInputs = [ pkgs.amp-cli pkgs.coreutils ];
    text = ''
      runner_id="$1"
      dirs=()
      for d in ${lib.escapeShellArgs ampRunnerDirs}; do
        [ -d "$d" ] && dirs+=("$(realpath "$d")")
      done
      if [ ''${#dirs[@]} -eq 0 ]; then
        echo "amp-runner: none of ${lib.concatStringsSep " " ampRunnerDirs} exist" >&2
        exit 1
      fi
      cd "''${dirs[0]}"
      extra=("''${dirs[@]:1}")

      # `dirs add` fails until the runner's control socket is up, and errors on
      # the runner's own directory, hence the retry and the slice.
      if [ ''${#extra[@]} -gt 0 ]; then
        (
          for _ in $(seq 60); do
            amp runner dirs add --runner-id "$runner_id" "''${extra[@]}" >/dev/null 2>&1 && exit 0
            sleep 1
          done
          echo "amp-runner: could not add ''${extra[*]}; run amp runner dirs add by hand" >&2
        ) &
      fi

      exec amp --no-tui --runner-id "$runner_id" --no-notifications --no-color
    '';
  };
in
{
  home.username = "james";
  home.homeDirectory = "/home/james";
  home.stateVersion = "26.05";

  programs.home-manager.enable = true;

  # programs.rex adds its ssh guard to ~/.ssh/config, which home-manager writes only with this on.
  programs.ssh = {
    enable = true;
    # Keep ssh's stock defaults instead of the Host * block home-manager would add.
    enableDefaultConfig = false;
  };

  programs.rex.enable = true;

  # The server listens only on its unix socket. Clients reach it through an ssh forward.
  services.rex.enable = true;

  # Headless Amp: `amp --no-tui` serves threads that ampcode.com starts on this
  # machine, in the directories listed in ampRunnerDirs above. Serve more ad hoc
  # with `amp runner dirs add`; the runner remembers them across restarts.
  # Needs a prior `amp login`.
  systemd.user.services.amp = {
    Unit = {
      Description = "Amp headless runner";
      After = [ "network-online.target" ];
      # A restart ends every thread the runner is serving, so a switch leaves a
      # running one alone. `just restart` offers to restart it after an upgrade.
      X-SwitchMethod = "keep-old";
    };
    Service = {
      # %H is the hostname, so `--executor runner:<host>` targets this box
      # instead of the random UUID Amp picks by default.
      ExecStart = "${amp-runner}/bin/amp-runner %H";
      # Threads run shell commands, so give them the user's tools rather than
      # systemd's bare PATH. Mirrors the personal bins in home/.zshenv.
      Environment = [
        "PATH=%h/.bun/bin:%h/bin:%h/.local/bin:%h/.nix-profile/bin:/nix/var/nix/profiles/default/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
      ];
      Restart = "on-failure";
      RestartSec = 5;
    };
    Install.WantedBy = [ "default.target" ];
  };

  # Amp's self-updater can't replace a store path, and an update outside Nix
  # would drift from flake.lock, so turn it off (this also stops the runner's
  # auto-update). Amp writes settings.json itself (`amp mcp add` and friends,
  # sometimes with secrets), so pin this one key instead of linking the file.
  home.activation.ampDisableUpdates = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    run ${pkgs.writeShellApplication {
      name = "amp-disable-updates";
      runtimeInputs = [ pkgs.jq pkgs.coreutils ];
      text = ''
        settings="$HOME/.config/amp/settings.json"
        mkdir -p "$(dirname "$settings")"
        [ -s "$settings" ] || echo '{}' > "$settings"
        if [ "$(jq -r '."amp.updates.mode"' "$settings")" != disabled ]; then
          jq '."amp.updates.mode" = "disabled"' "$settings" > "$settings.tmp"
          mv "$settings.tmp" "$settings"
        fi
      '';
    }}/bin/amp-disable-updates
  '';
}
