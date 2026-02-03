{
  description = "eo-connect";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-25.11";
    flake-utils.url = "github:numtide/flake-utils";
  };

  outputs = { self, nixpkgs, flake-utils, ... }@inputs:
    (flake-utils.lib.eachDefaultSystem (system:
      let
        pkgs = import nixpkgs {
          inherit system;
        };
      in
      {
        checks = {
          deploy-via-ssh-tunneling = pkgs.testers.runNixOSTest (
            let
              dev-user = "dev-user";
              target-user = "target-user";
              target-port = 4242;
            in
            {
              name = "Deploy via ssh tunneling";
              nodes =
                {
                  # This machine is the dev's machine who wants to deploy a build 
                  # to the target machine
                  dev_machine = { config, pkgs, ... }: {
                    system.stateVersion = "25.11";
                    environment.systemPackages = [ pkgs.hello ];
                  };
                  # This is the target machine where the dev wants to deploy
                  # This machine is not exposed to the dev's machine network
                  # It create a ssh connection to the bridge machine so the dev
                  # can connect to it via a ssh jump from the bridge machine
                  target_machine = { config, pkgs, ... }: {
                    system.stateVersion = "25.11";
                    # do not use host's nix store to avoid having hello in store already
                    virtualisation.useBootLoader = true;
                    users.users.root = {
                      openssh.authorizedKeys.keyFiles = [ ./dev-machine-ssh/dev_key.pub ];
                      hashedPasswordFile = pkgs.lib.mkForce null;
                      password = "target";
                    };
                    services.openssh = {
                    enable = true;
                    };
                    environment.etc."target_ssh_key" = {
                     source = ./target-machine-ssh/target_key;
                     mode = "0400";
                    };
                    systemd = {
                      services = {
                        ssh-tunneling = {
                          after = [ "network.target" ];
                          wantedBy = [ "multi-user.target" ];
                          serviceConfig = {
                            User = "root";
                            ExecStart = "${pkgs.openssh}/bin/ssh -NT -o StrictHostKeyChecking=accept-new -o ServerAliveInterval=60 -o ExitOnForwardFailure=yes -i /etc/target_ssh_key -R ${builtins.toString target-port}:localhost:22 ${target-user}@bridge_machine";
                            RestartSec = 3;
                            Restart = "always";
                          };
                        };
                      };
                    };
                  };
                  # This is the bridge machine that is accessible via ssh to both
                  # machines (dev and target)
                  bridge_machine = { config, pkgs, ... }: {
                    system.stateVersion = "25.11";
                    services.openssh.enable = true;
                    users.users = {
                      "${dev-user}" = {
                        isNormalUser = true;
                        password = "bridge";
                        openssh.authorizedKeys.keyFiles = [ ./dev-machine-ssh/dev_key.pub ];
                      };
                      "${target-user}" = {
                        isNormalUser = true;
                        openssh.authorizedKeys.keyFiles = [ ./target-machine-ssh/target_key.pub ];
                      };
                    };
                  };
                };
              testScript = { nodes, ... }: ''
                # Starting all machines
                dev_machine.wait_for_unit("default.target")
                bridge_machine.wait_for_unit("default.target")
                target_machine.wait_for_unit("default.target")

                # configure dev machine's ssh
                dev_machine.succeed("mkdir -p ~/.ssh")
                dev_machine.succeed("cp ${./dev-machine-ssh/dev_key} ~/.ssh/id_ed25519")
                dev_machine.succeed("cp ${./dev-machine-ssh/dev_key.pub} ~/.ssh/id_ed25519.pub")
                dev_machine.succeed("chmod -R 400 ~/.ssh")

                target_machine.wait_for_unit("ssh-tunneling")

                # register bridge_machine as a known machine
                dev_machine.succeed("ssh -o BatchMode=true -o StrictHostKeyChecking=accept-new ${dev-user}@bridge_machine hostname")

                # confirm that a connection via ssh tunneling is possible using localhost as target host name
                dev_machine.succeed("ssh -o BatchMode=true -o StrictHostKeyChecking=accept-new -J ${dev-user}@bridge_machine -p ${builtins.toString target-port} root@localhost hostname")

                # confirm that a connection via ssh tunneling is possible using 127.0.0.1 as target host name
                dev_machine.succeed("ssh -o BatchMode=true -o StrictHostKeyChecking=accept-new -J ${dev-user}@bridge_machine -p ${builtins.toString target-port} root@127.0.0.1 hostname")

                # target machine doesn't have the hello program
                target_machine.fail("${pkgs.lib.getExe pkgs.hello}")

                # copy a closure using localhost
                dev_machine.succeed("""NIX_SSHOPTS="-J ${dev-user}@bridge_machine -p ${builtins.toString target-port}" nix-copy-closure --to root@localhost ${pkgs.hello}""")

                # target machine now should have the hello program but doesn't **PROBLEM IS HERE**
                target_machine.fail("${pkgs.lib.getExe pkgs.hello}")

                # copy a closure using 127.0.0.1
                dev_machine.succeed("""NIX_SSHOPTS="-J ${dev-user}@bridge_machine -p ${builtins.toString target-port}" nix-copy-closure --to root@127.0.0.1 ${pkgs.hello}""")

                # target machine now have the hello program
                target_machine.succeed("${pkgs.lib.getExe pkgs.hello}")
              '';
            }
          );
        };
      }));
}
