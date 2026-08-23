-- SPDX-License-Identifier: GPL-3.0-or-later

local desc = [[
  # 2v2排位4人

  等待房间中前两名玩家为一队，后两名玩家为一队。开局时随机决定两队分别进入一、四号位或二、三号位；
  游戏座次仍固定为一、二、三、四号位，一、四号位为一队，二、三号位为另一队。

  两队共享一个十六将候选池。候选武将按二、一、四、三的顺序轮流抓取，循环四轮；每名角色抓取四张，
  因此每队拥有八名共享候选武将。

  选将时队友共享候选池，可看到队友的推荐和预选，再各自确认一名不同的武将上场。

  一名角色死亡后，同队的另一名角色摸一张牌。队友之间互相可见手牌。

  第一回合角色的摸牌阶段少摸一张牌，四号位额外获得一张初始手牌。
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

  -- 候选池中的真名不能在后续换将类效果中再次进入武将牌堆。
  for i = #room.general_pile, 1, -1 do
    local general = Fk.generals[room.general_pile[i]]
    if general and selectedTrueNames[general.trueName] then
      table.remove(room.general_pile, i)
    end
  end

  return result
end

local function getLogic()
  ---@class Deng2v2FourLogic: GameLogic
  local logic = GameLogic:subclass("Deng2v2FourLogic")

  function logic:initialize(room)
    GameLogic.initialize(self, room)
    -- GameLogic:run会在assignRoles前洗一次room.players，因此须先保存等待房间槽位顺序。
    self.waiting_room_order = table.simpleClone(room.players)
    -- 固定抓将和固定队伍流程不允许自由选将。
    room.settings._game = room.settings._game or {}
    room.settings._game.enableFreeAssign = false
  end

  function logic:assignRoles()
    local room = self.room
    local waitingOrder = self.waiting_room_order
    if not waitingOrder or #waitingOrder ~= 4 then
      waitingOrder = table.simpleClone(room.players)
    end

    -- 等待房间1、2号槽为一队，3、4号槽为一队；只随机两队落在哪一侧。
    local side = { "team14", "team23" }
    room:shuffleTable(side)
    if side[1] == "team14" then
      -- 槽位1/2 -> 座次1/4；槽位3/4 -> 座次2/3。
      room.players = { waitingOrder[1], waitingOrder[3], waitingOrder[4], waitingOrder[2] }
    else
      -- 槽位1/2 -> 座次2/3；槽位3/4 -> 座次1/4。
      room.players = { waitingOrder[3], waitingOrder[1], waitingOrder[2], waitingOrder[4] }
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

    local team14Players = { room.players[1], room.players[4] }
    local team23Players = { room.players[2], room.players[3] }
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
      if table.contains(team14Players, player) then
        room:setBanner("@&deng_team14_generals", team14Generals)
      else
        room:setBanner("@&deng_team23_generals", team23Generals)
      end
    end

    local function chooseGeneral(player)
      local isTeam14 = table.contains(team14Players, player)
      local mySelected = isTeam14 and team14Selected or team23Selected
      local otherSelected = isTeam14 and team23Selected or team14Selected
      local myGenerals = isTeam14 and team14Generals or team23Generals
      local teamName = isTeam14 and "deng_team14" or "deng_team23"

      -- 抓将时队友也打开同一界面，但只有当前角色可以确认。
      -- 这里直接使用 MiniGame 的新版协议（component/data），避免旧版
      -- askToCustomDialog 的 path/data 字段在当前客户端无法创建组件。
      local friend = isTeam14 and (player == room.players[1] and room.players[4] or room.players[1]) or
        (player == room.players[2] and room.players[3] or room.players[2])
      local draftData = {
        generals = allGenerals,
        my_selected = mySelected,
        ur_selected = otherSelected,
        active_player_id = player.id,
        prompt = "#deng_2v2_4-choose:::" .. teamName,
      }
      local activeOnline = player.serverplayer:getState() == fk.Player_Online
      local friendOnline = friend.serverplayer:getState() == fk.Player_Online
      local result = ""

      if activeOnline then
        -- 当前抓将者是真人：只询问需要显示界面的真人，当前玩家确认即结束。
        local participants = { player }
        if friendOnline then table.insert(participants, friend) end
        local req = Request:new(participants, "MiniGame", 1)
        req.focus_text = "deng_2v2_4_mode"
        req.receive_decode = false
        req.timeout = room:getSettings("generalTimeout")
        for _, p in ipairs(participants) do
          local data = table.simpleClone(draftData)
          data.friend_id = p == player and friend.id or player.id
          p.mini_game_data = { type = "deng_2v2_4_draft", data = data }
          req:setData(p, p.mini_game_data)
          req:setDefaultReply(p, "")
        end
        req:ask()
        result = req:getResult(player)
        for _, p in ipairs(participants) do p.mini_game_data = nil end
      elseif friendOnline then
        -- 当前抓将者是机器人、队友是真人：给真人短暂展示只读推荐框，
        -- 随后机器人自动确认；不能让无确认按钮的真人烧完整条计时。
        local data = table.simpleClone(draftData)
        data.friend_id = player.id
        friend.mini_game_data = { type = "deng_2v2_4_draft", data = data }
        local req = Request:new(friend, "MiniGame")
        req.focus_text = "deng_2v2_4_mode"
        req.receive_decode = false
        req.timeout = math.min(2, room:getSettings("generalTimeout"))
        req:setData(friend, friend.mini_game_data)
        req:setDefaultReply(friend, "")
        req:ask()
        if data.recommended ~= nil then
          result = { ids = { data.recommended } }
        end
        friend.mini_game_data = nil
      end

      local selected = {}
      if type(result) == "table" and type(result.ids) == "table" then
        for _, rawId in ipairs(result.ids) do
          local id = tonumber(rawId)
          local general = id and allGenerals[id + 1]
          if general and not table.contains(table.connect(mySelected, otherSelected), id) then
            table.insert(mySelected, id)
            table.insert(myGenerals, general)
            table.insert(selected, general)
          end
        end
      end

      if #selected == 0 then
        local occupied = table.connect(mySelected, otherSelected)
        for index, general in ipairs(allGenerals) do
          if not table.contains(occupied, index - 1) then
            table.insert(mySelected, index - 1)
            table.insert(myGenerals, general)
            table.insert(selected, general)
            break
          end
        end
      end

      room:sendLog{
        type = "#1v1ChooseGeneralsLog",
        arg = teamName,
        arg2 = selected[1] or "",
        arg3 = "",
        toast = true,
      }
      updateDraftBanner(player)
    end

    -- 每名角色抓四张，共十六张；顺序为二、一、四、三的循环。
    local draftOrder = { room.players[2], room.players[1], room.players[4], room.players[3] }
    for _ = 1, 4 do
      for _, player in ipairs(draftOrder) do
        chooseGeneral(player)
      end
    end

    -- 两名队友同时看到本队共享的八将池，分别预选、推荐并确认一名武将。
    local request = room:askToMiniGame(room.players, {
      skill_name = "deng_2v2_4_mode",
      game_type = "deng_2v2_4_sel",
      data_table = {
        [room.players[1].id] = { friend_id = room.players[4].id, generals = team14Generals },
        [room.players[4].id] = { friend_id = room.players[1].id, generals = team14Generals },
        [room.players[2].id] = { friend_id = room.players[3].id, generals = team23Generals },
        [room.players[3].id] = { friend_id = room.players[2].id, generals = team23Generals },
      },
      timeout = room:getSettings("generalTimeout"),
    })

    room:setBanner("@&deng_team14_generals", 0)
    room:setBanner("@&deng_team23_generals", 0)

    local function chooseDistinctResult(player, candidates, used)
      local result = request:getResult(player)
      if type(result) == "string" and table.contains(candidates, result) and not table.contains(used, result) then
        table.insert(used, result)
        return result
      end
      for _, general in ipairs(candidates) do
        if not table.contains(used, general) then
          table.insert(used, general)
          return general
        end
      end
      return candidates[1]
    end

    local team14Lineup, team23Lineup = {}, {}
    team14Lineup[1] = chooseDistinctResult(room.players[1], team14Generals, {})
    team14Lineup[2] = chooseDistinctResult(room.players[4], team14Generals, { team14Lineup[1] })
    team23Lineup[1] = chooseDistinctResult(room.players[2], team23Generals, {})
    team23Lineup[2] = chooseDistinctResult(room.players[3], team23Generals, { team23Lineup[1] })

    local lineup = {
      team14Lineup[1],
      team23Lineup[1],
      team23Lineup[2],
      team14Lineup[2],
    }
    for index, player in ipairs(room.players) do
      room:setPlayerGeneral(player, lineup[index], true, true)
      room:findGeneral(lineup[index])
    end

    room:askToChooseKingdom(room.players)
  end

  return logic
end

local mode = fk.CreateGameMode{
  name = "deng_2v2_4_mode",
  minPlayer = 4,
  maxPlayer = 4,
  rule = "#m_2v2_rule&",
  blacklist = function(self, package)
    return table.contains(package.game_modes_blacklist or Util.DummyTable, "m_2v2_mode") or
      (package.game_modes_whitelist and
        not table.contains(package.game_modes_whitelist, "m_2v2_mode"))
  end,
  feasible = function(self, settings)
    return settings.playerNum == 4
  end,
  logic = getLogic,
  main_mode = "2v2_mode",
  surrender_func = function(self, playedTime, player)
    return {
      { text = "time limitation: 1 min", passed = playedTime >= 60 },
      {
        text = "2v2: left you alive",
        passed = table.find(Fk:currentRoom().players, function(p)
          return p.role == player.role and p ~= player and p.dead and p.rest == 0
        end) ~= nil,
      },
    }
  end,
  winner_getter = function(self, victim)
    if not victim.surrendered and victim.rest > 0 then
      return ""
    end

    local alive = table.filter(victim.room.players, function(player)
      return not player.surrendered and not (player.dead and player.rest == 0)
    end)
    if #alive == 0 then return "" end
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
  ["deng_2v2_4_mode"] = "2v2排位4人",
  [":deng_2v2_4_mode"] = desc,
  ["#deng_2v2_4-choose"] = "你是[%arg]，请选择1张武将牌加入本方候选池",
}

Fk:addMiniGame{
  name = "deng_2v2_4_draft",
  qml_path = "packages/deng_mode/qml/deng_2v2_4_draft",
  default_choice = function()
    return ""
  end,
  update_func = function(player, data)
    local room = player.room
    local miniData = player.mini_game_data and player.mini_game_data.data
    if not miniData then return end
    if data[1] == "recommend" then
      miniData.recommended = tonumber(data[2])
    end
    local friend = room:getPlayerById(miniData.friend_id)
    if friend then
      friend:doNotify("UpdateMiniGame", data)
    end
  end,
}

Fk:addMiniGame{
  name = "deng_2v2_4_sel",
  qml_path = "packages/deng_mode/qml/deng_2v2_4_shared",
  default_choice = function(player, data)
    return data.generals[1]
  end,
  update_func = function(player, data)
    local room = player.room
    local miniData = player.mini_game_data.data
    local friend = room:getPlayerById(miniData.friend_id)
    if friend then
      friend:doNotify("UpdateMiniGame", data)
    end
  end,
}

return mode
