{ lib, ... }:
{
  my.machine = {
    username = "aurora";
    hostName = "aurora";
    diskLayout = "existing-partitions";

    # The guards block real builds until the reviewed local values are present.
    diskDevice = lib.mkDefault "/dev/disk/by-id/REPLACE_AURORA_DISK";
    efiDevice = lib.mkDefault "/dev/disk/by-partuuid/REPLACE_AURORA_ESP";
    rootDevice = lib.mkDefault "/dev/disk/by-partuuid/REPLACE_AURORA_ROOT";
  };
}
