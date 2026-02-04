# The goal

We encounter the issue when trying to deploy a NixOS configuration from a remote developer's computer to a target 
computer located in our company's premise. 

Here is a quick overview on how a remote developer can access our network.

We identify 3 computers :
- The bridge server is a server, exposed to the internet, hosted somewhere in the cloud.
- The developer's computer is not exposed to the internet and behind the firewall of the developer's network
- The target computer is not exposed to the internet and behind the company's network.

A service is setup on the target computer in order to setup a ssh connection to the bridge and expose a ssh port 
(reverse tunneling) that is only accessible by the connected users to the bridge (meaning the port is not open on the 
bridge's firewall).
The command is something like :
```bash
ssh -R 4242:localhost:22 target-user@bridge_machine
```

The developer can then connect with `ssh` to the bridge and jump from there to connect to the target.
The command is something like :
```bash
ssh -J dev-user@bridge_machine -p 4242 root@localhost
```
The developer would then have a shell as root on the target's computer.

Here a schema showing this :

```mermaid
flowchart TB
    subgraph Personal network 
        dev[Developer's computer]
    end
    bridge[Bridge server on internet]
    subgraph Company network
        target[Target computer]
    end
    target ==ssh -R==> bridge
    dev --ssh -J--> bridge --> target
    linkStyle 1,2 stroke:green;
```

# The issue

In theory, we should be able to deploy with something like :
```bash
NIX_SSHOPTS="-J dev-user@bridge_machine -p 4242" nixos-rebuild switch --target-host root@localhost
```

But this fails because nothing is copied to the target.

# This repository

In this repository, the issue and the workaround are shown in a test contained in the `flake.nix` file.
To run it, use `nix flake check`. It should be green as it aims to demonstrate the issue as well as the workaround.

The issue is demonstrated via the `fail` line 117 showing that the copy line 114 didn't work.

The workaround is demaonstrated via the `succeed` line 123 showing that the copy on line 120 worked.

# The analysis

We discovered that the fact that the target is `localhost` is causing the issue. And that a simple `nix-copy-closure` 
would reproduce the issue (this is what is used in this repository's test).

It seems that when nix sees `localhost` as a target, it actually doesn't use `ssh`. This is confirmed in 
[a github issue](https://github.com/NixOS/nixpkgs/issues/299996). Thus the jump is never made and we are
talking to ourselves.

# The workaround

Using `127.0.0.1` solves the issue as well as using `localhost.` (note the dot at the end) because then `nix` 
doesn't match on `localhost` and does use `ssh` which jumps properly.
