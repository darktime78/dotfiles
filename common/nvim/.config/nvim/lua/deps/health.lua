-- :checkhealth deps — the programs this config uses (lua/util/deps.lua)
return {
  check = function()
    require("util.deps").check()
  end,
}
