#!/usr/bin/env bash
# Select a hardware VA-API render node from DRM sysfs; never select a software renderer.
tmos_select_vaapi_device() {
  local drm_root=${TMOS_DRM_SYSFS_ROOT:-/sys/class/drm}
  local device_root=${TMOS_DRM_DEVICE_ROOT:-/dev/dri}
  local node vendor device_id
  for node in "$drm_root"/renderD*; do
    [[ -d $node ]] || continue
    vendor=$(<"$node/device/vendor") 2>/dev/null || continue
    [[ $vendor == 0x1002 || $vendor == 0x8086 ]] || continue
    [[ -r $node/device/device ]] && device_id=$(<"$node/device/device") || device_id=
    [[ -e $device_root/${node##*/} && -r $device_root/${node##*/} && -w $device_root/${node##*/} ]] || continue
    TMOS_VAAPI_DEVICE="$device_root/${node##*/}"
    TMOS_VAAPI_VENDOR=$vendor
    TMOS_VAAPI_DEVICE_ID=$device_id
    if [[ $vendor == 0x8086 && $device_id =~ ^0x0*15(2|6|a|e)$ ]]; then
      TMOS_VAAPI_DRIVER=i965
    elif [[ $vendor == 0x8086 ]]; then
      TMOS_VAAPI_DRIVER=iHD
    else
      TMOS_VAAPI_DRIVER=radeonsi
    fi
    export TMOS_VAAPI_DEVICE TMOS_VAAPI_VENDOR TMOS_VAAPI_DEVICE_ID TMOS_VAAPI_DRIVER
    return 0
  done
  return 1
}
