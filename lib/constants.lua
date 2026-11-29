-- Names and numbers shared by the data stage (lib/machine.lua) and the
-- control stage (control.lua). No data.raw access, so both stages can load it.

return {
  -- The dedicated pallet machine's prototypes.
  PACKER = "pallet-machine",
  UNPACKER = "pallet-machine-unpacker",
  POWER = "pallet-machine-power",

  -- Power draw of the pallet machine in either mode, in watts (100kW).
  ENERGY_WATTS = 100000,
}
