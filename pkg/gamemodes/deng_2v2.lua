-- SPDX-License-Identifier: GPL-3.0-or-later

local desc = [[
  # 2v2双排

  两名玩家分别控制一、四号位和二、三号位，以公共十六将池进行轮选。

  座位顺序固定为一、二、三、四号位；身份顺序为忠臣、反贼、反贼、忠臣。

  一名角色死亡后，同阵营的另一名角色摸一张牌。队友之间互相可见手牌。

  第一回合角色的摸牌阶段少摸一张牌，四号位额外获得一张初始手牌。

  二、三号位阵营先选一名，然后双方依次选两名，最后由二、三号位阵营选择一名。
  双方各获得八名候选武将，并从中选择两名武将上场。
]]

--- 从所有可用武将中随机抽取不同真名的候选武将，并为每个真名随机选择一个形态。
---@param room Room
---@param n integer
---@return string[]
local function getUniqueGeneralCandidates(room, n)
  local groups = {}
  local trueNames = {}

  for name, general in pairs(Fk.generals) do
    if Fk:canUseGeneral(name) then
      local trueName = general.trueName
      if not groups[trueName] then
        groups[trueName] = {}
        table.insert(trueNames, trueName)
      end
      table.insert(groups[trueName], name)
    end
  end

  if #trueNames < n then return {} end

  room:shuffleTable(trueNames)
  local selectedTrueNames = {}
  local result = {}
  for i = 1, n do
    local trueName = trueNames[i]
    local variants = groups[trueName]
    room:shuffleTable(variants)
    table.insert(result, variants[1])
    selectedTrueNames[trueName] = true
  end

  -- 这些人物已经进入候选池，不应再被后续更换武将类效果从武将牌堆中抽到。
  for i = #room.general_pile, 1, -1 do
    local general = Fk.generals[room.general_pile[i]]
    if general and selectedTrueNames[general.trueName] then
      table.remove(room.general_pile, i)
    end
  end

  return result
end

---@param room Room
local function summonControlledPlayers(room)
  local first = room.players[1]
  local second = room.players[2]

  local firstBuddy = room:summonPlayer(first, second, {
    skip_preparation = true,
    send_log = false,
  })
  ---@cast firstBuddy -nil

  local secondBuddy = room:summonPlayer(second, second, {
    skip_preparation = true,
    send_log = false,
  })
  ---@cast secondBuddy -nil

  room:swapSeat(second, firstBuddy, false)
end

local function getLogic()
  ---@class Deng2v2Logic: GameLogic
  local logic = GameLogic:subclass("Deng2v2Logic")

  function logic:initialize(room)
    GameLogic.initialize(self, room)
    room:setBanner("is_2v2_duel", true)
    -- 一人控制多个角色时不支持手气卡；固定选将流程也不允许自由选将。
    room.settings._game = room.settings._game or {}
    room.settings._game.luckTime = 0
    room.settings._game.enableFreeAssign = false
  end

  function logic:assignRoles()
    local room = self.room
    summonControlledPlayers(room)

    ---@return ServerPlayer[]
    local function getOtherPlayers(player)
      local result = table.simpleClone(room.players)
      table.removeOne(result, player)
      return result
    end

    local function getPlayerByScreenName(name)
      return table.find(room.players, function(player)
        return player._splayer:getScreenName() == name
      end)
    end

    local coreRoom = room.room
    local coreOwner = coreRoom:getOwner()
    local owner = getPlayerByScreenName(coreOwner:getScreenName())
    local buddy = table.find(getOtherPlayers(owner), function(player)
      return player.id < 0 and player.serverplayer == coreOwner
    end)

    if buddy then
      local buddySeat = { 4, 3, 2, 1 }
      local ownerSeat = math.random(1, 4)
      local others = getOtherPlayers(owner)
      table.removeOne(others, buddy)
      table.shuffle(others)

      local players = {}
      players[ownerSeat] = owner
      players[buddySeat[ownerSeat]] = buddy
      if ownerSeat == 1 or ownerSeat == 4 then
        players[2] = others[1]
        players[3] = others[2]
      else
        players[1] = others[1]
        players[4] = others[2]
      end
      room.players = players
    else
      table.shuffle(room.players)
    end

    local roles = { "loyalist", "rebel", "rebel", "loyalist" }
    for index, player in ipairs(room.players) do
      player.role = roles[index]
    end

    room.players[1]:addBuddy(room.players[4])
    room.players[4]:addBuddy(room.players[1])
    room.players[2]:addBuddy(room.players[3])
    room.players[3]:addBuddy(room.players[2])

    self.start_role = roles[1]
    -- 复用标准选将流程对主公位置的处理，进入选将后立即恢复真实身份。
    room.players[1].role = "lord"
  end

  function logic:chooseGenerals()
    local room = self.room
    local lord = room:getLord()
    room:setCurrent(lord)
    lord.role = self.start_role

    for _, player in ipairs(room.players) do
      room:setPlayerProperty(player, "role_shown", true)
      room:broadcastProperty(player, "role")
    end

    -- 一号位代表一、四号位阵营，二号位代表二、三号位阵营。
    local team14 = room.players[1]
    local team23 = room.players[2]
    local allGenerals = getUniqueGeneralCandidates(room, 16)
    if #allGenerals < 16 then
      room:sendLog{
        type = "#NoGeneralDraw",
        toast = true,
      }
      room:gameOver("")
      return
    end

    local team14Generals, team23Generals = {}, {}
    local team14Selected, team23Selected = {}, {}

    local function updateDraftBanner(player)
      if player == team14 then
        room:setBanner("@&deng_team14_generals", team14Generals)
      else
        room:setBanner("@&deng_team23_generals", team23Generals)
      end
    end

    local function chooseGeneral(player, number)
      local isTeam14 = player == team14
      local mySelected = isTeam14 and team14Selected or team23Selected
      local otherSelected = isTeam14 and team23Selected or team14Selected
      local myGenerals = isTeam14 and team14Generals or team23Generals
      local teamName = isTeam14 and "deng_team14" or "deng_team23"
      local prompt = "#deng_2v2-choose:::" .. teamName .. ":" .. number

      local result = room:askToCustomDialog(player, {
        skill_name = "deng_2v2_mode",
        component = {
          url = "packages/gamemode/qml/1v1.qml",
          prop = {
            generals = allGenerals,
            num = number,
            my_selected = mySelected,
            ur_selected = otherSelected,
            prompt = prompt,
            no_convert = true,
          },
        },
      })

      local selected = {}
      if result ~= "" then
        ---@cast result any
        for index, id in ipairs(result.ids) do
          local general = result.generals[index]
          -- 以客户端实际确认的展示武将为准，同步更新公共池。
          allGenerals[id + 1] = general
          table.insert(mySelected, id)
          table.insert(myGenerals, general)
          table.insert(selected, general)
        end
      else
        local occupied = table.connect(mySelected, otherSelected)
        for index, general in ipairs(allGenerals) do
          if not table.contains(occupied, index - 1) then
            table.insert(mySelected, index - 1)
            table.insert(myGenerals, general)
            table.insert(selected, general)
            if #selected == number then
              break
            end
          end
        end
      end

      room:sendLog{
        type = "#1v1ChooseGeneralsLog",
        arg = teamName,
        arg2 = selected[1],
        arg3 = selected[2] or "",
        toast = true,
      }
      updateDraftBanner(player)
    end

    -- 二三阵营先选：1-2-2-2-2-2-2-2-1，共十六名武将。
    chooseGeneral(team23, 1)
    chooseGeneral(team14, 2)
    chooseGeneral(team23, 2)
    chooseGeneral(team14, 2)
    chooseGeneral(team23, 2)
    chooseGeneral(team14, 2)
    chooseGeneral(team23, 2)
    chooseGeneral(team14, 2)
    chooseGeneral(team23, 1)

    local request = Request:new({ team14, team23 }, "AskForGeneral")
    request.timeout = room:getSettings("generalTimeout")
    request:setData(team14, { team14Generals, 2, true })
    request:setDefaultReply(team14, room:tableRandomPick(team14Generals, 2))
    request:setData(team23, { team23Generals, 2, true })
    request:setDefaultReply(team23, room:tableRandomPick(team23Generals, 2))

    room:doBroadcastNotify(
      "ShowToast",
      Fk:translate("deng_2v2_choose_lineup"),
      { team14, team23 }
    )
    request:ask()

    room:setBanner("@&deng_team14_generals", 0)
    room:setBanner("@&deng_team23_generals", 0)

    local team14Result = request:getResult(team14)
    local team23Result = request:getResult(team23)
    local lineup = {
      team14Result[1],
      team23Result[1],
      team23Result[2],
      team14Result[2],
    }

    for index, player in ipairs(room.players) do
      room:setPlayerGeneral(player, lineup[index], true, true)
      room:findGeneral(lineup[index])
    end

    room:askToChooseKingdom(room.players)
  end

  function logic:attachSkillToPlayers()
    GameLogic.attachSkillToPlayers(self)

    local room = self.room
    if room:getSettings("enableLimitFeiyang") then
      room:handleAddLoseSkills(room.players[4], "m_2v2_feiyang", nil, false)
    end
  end

  return logic
end

local mode = fk.CreateGameMode{
  name = "deng_2v2_mode",
  minPlayer = 2,
  maxPlayer = 2,
  rule = "#m_2v2_rule&",
  -- 完全继承官方2v2的包兼容规则，避免模式专属卡包误入牌堆。
  blacklist = function(self, package)
    return table.contains(package.game_modes_blacklist or Util.DummyTable, "m_2v2_mode") or
      (package.game_modes_whitelist and
        not table.contains(package.game_modes_whitelist, "m_2v2_mode"))
  end,
  feasible = function(self, settings)
    return settings.playerNum == 2
  end,
  logic = getLogic,
  main_mode = "2v2_mode",
  surrender_func = function(self, playedTime)
    return {
      {
        text = "time limitation: 1 min",
        passed = playedTime >= 60,
      },
    }
  end,
  winner_getter = function(self, victim)
    if victim.surrendered then
      return victim.role == "loyalist" and "rebel" or "loyalist"
    end
    if victim.rest > 0 then
      return ""
    end

    local alive = table.filter(victim.room.players, function(player)
      return not player.surrendered and not (player.dead and player.rest == 0)
    end)
    local winner = alive[1].role
    for _, player in ipairs(alive) do
      if player.role ~= winner then
        return ""
      end
    end
    return winner
  end,
  reward_punish = function(self, victim, killer)
    for _, player in ipairs(victim.room.alive_players) do
      if player.role == victim.role and not player.dead then
        player:drawCards(1, "game_rule")
      end
    end
  end,
}

local W = require "ui_emu.preferences"
mode.ui_settings = {
  W.PreferenceGroup {
    title = "Game Rule",
    W.SwitchRow {
      _settingsKey = "enableLimitFeiyang",
      title = "m_2v2_limit_feiyang",
    },
  },
}

Fk:loadTranslationTable{
  ["deng_2v2_mode"] = "2v2双排",
  [":deng_2v2_mode"] = desc,
  ["deng_team14"] = "一四号位阵营",
  ["deng_team23"] = "二三号位阵营",
  ["#deng_2v2-choose"] = "你是[%arg]，请选择 %arg2 张武将牌作为备选",
  ["@&deng_team14_generals"] = "一四号位阵营已选武将",
  ["@&deng_team23_generals"] = "二三号位阵营已选武将",
  ["deng_2v2_choose_lineup"] = "请从本方八名候选中选择两名武将，从左到右对应本方两个座位",
}

return mode
