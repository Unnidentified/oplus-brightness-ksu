# Limitations

## Hardware confirmation status

| Feature | Status |
|---|---|
| Manual max brightness unlock | Confirmed working on a base OnePlus 15 (CPH2747) |
| Auto brightness unlock (`dynamic_brightness_range_config.xml` + curve tail) | Confirmed working on a base OnePlus 15 (CPH2747, v1.9) |
| Installer, boot, and action tests | Passing locally (macOS/Linux) and on Linux CI against synthetic fixtures |

Before earlier repo cleanup, the installer was also simulated against stock files for the 20 codenames in the original Hydrostellaire module. Those stock files are not stored in this repository.

## Scope and supported devices

- Only supports OnePlus, Realme and Oppo ROMs that ship `display_brightness_*.xml` configs (typically under `my_product/vendor/etc`, `my_product/etc`, or standard vendor/system `etc` directories).
- Devices that do not ship those files are rejected cleanly at install time.
- If a device's stock config already has every targeted cap at or above the table limit (and the curve already hits panel top nit by 120000 lux), the installer aborts as a no-op.

## What this module does not do

- Does not raise peak or HDR brightness past what the panel table describes.
- Does not bypass thermal throttling. Sustained max brightness will still dim as the phone heats up.
- Does not touch minimum brightness.
- Does not touch per-app brightness lists, comfortable brightness sections, single-pulse sections, HDR or game sections, or camera and temperature caps.
- Does not include audio, camera, refresh rate, blur, animation, performance or thermal tweaks.
- Does not run background daemons or make network requests.

## Hardware risks

Unlocking sustained manual and auto maximum brightness increases heat output, battery drain, and OLED burn-in risk when left near max for long periods. Thermal limits remain active as stock firmware intends.
