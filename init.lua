-- SPDX-License-Identifier: GPL-3.0-or-later

local extension = Package:new("deng_mode", Package.SpecialPack)

extension:addGameMode(require "packages.deng_mode.pkg.gamemodes.deng_2v2")
extension:addGameMode(require "packages.deng_mode.pkg.gamemodes.deng_2v2_4")

Fk:loadTranslationTable{
  ["deng_mode"] = "自定义模式",
}

return { extension }
