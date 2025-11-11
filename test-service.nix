{...}: {
  services.pd = {
    pd1 = {
      enable = true;
      clientUrls = "http://127.0.0.1:2379";
      peerUrls = "http://127.0.0.1:2380";
      dataDir = "/var/lib/pd/pd1";
      initialCluster = "pd1=http://127.0.0.1:2380";
    };
    pd2 = {
      enable = true;
      clientUrls = "http://127.0.0.1:2479";
      peerUrls = "http://127.0.0.1:2480";
      dataDir = "/var/lib/pd/pd2";
      initialCluster = "pd1=http://127.0.0.1:2380,pd2=http://127.0.0.1:2480";
    };
  };

  # For nixos-shell compatibility
  users.users.root.initialPassword = "test";
  services.getty.autologinUser = "root";
}
