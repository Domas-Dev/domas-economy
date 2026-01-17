local ESX = exports['es_extended']:getSharedObject()

CreateThread(function()
  local rn = GetCurrentResourceName()
  if rn ~= Config.RequiredResourceName then
    StopResource(rn)
  end
end)

local UsersHasNameColumn = false
CreateThread(function()
  local ok, cols = pcall(function()
    return MySQL.query.await([[SHOW COLUMNS FROM users LIKE 'name']])
  end)
  UsersHasNameColumn = (ok and cols and cols[1]) and true or false
end)

local function isAllowed(src)
  if Config.AllowAce and IsPlayerAceAllowed(src, Config.AcePerm) then
    return true
  end

  local xPlayer = ESX.GetPlayerFromId(src)
  if not xPlayer then return false end

  local group = xPlayer.getGroup and xPlayer.getGroup() or 'user'
  return Config.AllowedGroups[group] == true
end

local function makeToken(src)
  local t = os.time()
  return ('%s:%s:%s'):format(src, t, Config.Secret), t
end

local function checkToken(src, token)
  if type(token) ~= 'string' then return false end
  if not token:find(('^%s:'):format(src)) then return false end
  if not token:find(Config.Secret, 1, true) then return false end
  return true
end

local function safeJsonDecode(str)
  if not str or str == '' then return nil end
  local ok, obj = pcall(json.decode, str)
  if ok then return obj end
  return nil
end

local function safeJsonEncode(obj)
  local ok, s = pcall(json.encode, obj)
  if ok then return s end
  return '{}'
end

local function parseAccounts(accountsJson)
  local accounts = safeJsonDecode(accountsJson) or {}
  local bank = tonumber(accounts.bank) or 0
  local money = tonumber(accounts.money) or 0
  local black = tonumber(accounts.black_money) or 0
  return bank, money, black
end

local function setAccountInJson(accountsJson, accountName, newValue)
  local accounts = safeJsonDecode(accountsJson) or {}
  accounts[accountName] = tonumber(newValue) or 0
  return safeJsonEncode(accounts)
end

local function getOnlineSnapshot()
  local online = {}
  for _, src in ipairs(GetPlayers()) do
    local id = tonumber(src)
    local xPlayer = ESX.GetPlayerFromId(id)
    if xPlayer then
      local identifier = xPlayer.identifier
      online[identifier] = {
        src = id,
        name = GetPlayerName(id) or (xPlayer.getName and xPlayer.getName()) or 'Unknown',
        group = xPlayer.getGroup and xPlayer.getGroup() or 'user',
        job = (xPlayer.job and xPlayer.job.name) or 'unknown'
      }
    end
  end
  return online
end

local function countVehiclesByOwner()
  local rows = MySQL.query.await([[
    SELECT owner, COUNT(*) as c
    FROM owned_vehicles
    GROUP BY owner
  ]])

  local map = {}
  for _, r in ipairs(rows or {}) do
    map[r.owner] = tonumber(r.c) or 0
  end
  return map
end

local function oxFetchAllOwners()
  local ok, rows = pcall(function()
    return MySQL.query.await([[
      SELECT owner, data
      FROM ox_inventory
      WHERE owner IS NOT NULL AND owner != ''
    ]])
  end)
  if not ok or not rows then return nil end
  return rows
end

local function oxCountItemFromData(dataTbl, itemName)
  local sum = 0
  if type(dataTbl) ~= 'table' then return 0 end
  for _, item in pairs(dataTbl) do
    if type(item) == 'table' then
      local name = item.name or item.item
      local count = tonumber(item.count or item.amount or 0) or 0
      if name == itemName then
        sum = sum + count
      end
    end
  end
  return sum
end

local function oxInventoryMoneyByOwner(itemName)
  if not Config.ShowOxInventoryMoney then return {} end
  local rows = oxFetchAllOwners()
  if not rows then return {} end

  local map = {}
  for _, r in ipairs(rows) do
    local owner = r.owner
    local data = safeJsonDecode(r.data)
    local sum = oxCountItemFromData(data, itemName)
    if sum > 0 then map[owner] = sum end
  end
  return map
end

local function oxRemoveCashOffline(identifier, itemName, amount)
  amount = tonumber(amount) or 0
  if amount <= 0 then return true end

  local row = MySQL.single.await([[
    SELECT data FROM ox_inventory
    WHERE owner = ?
    LIMIT 1
  ]], { identifier })

  if not row or not row.data then
    return true
  end

  local data = safeJsonDecode(row.data) or {}
  local left = amount

  for k, item in pairs(data) do
    if type(item) == 'table' then
      local name = item.name or item.item
      local count = tonumber(item.count or item.amount or 0) or 0

      if name == itemName and count > 0 and left > 0 then
        local take = math.min(count, left)
        left = left - take

        local newCount = count - take
        if item.count ~= nil then item.count = newCount end
        if item.amount ~= nil then item.amount = newCount end
        if newCount <= 0 then data[k] = nil end
      end
    end
    if left <= 0 then break end
  end

  MySQL.update.await([[
    UPDATE ox_inventory
    SET data = ?
    WHERE owner = ?
  ]], { safeJsonEncode(data), identifier })

  return true
end

local function buildPlayersList()
  local online = getOnlineSnapshot()
  local vehicles = countVehiclesByOwner()
  local oxMoney = oxInventoryMoneyByOwner(Config.OxCashItem)

  local users
  if UsersHasNameColumn then
    users = MySQL.query.await([[
      SELECT identifier, firstname, lastname, name, accounts, job, job_grade
      FROM users
      WHERE identifier IS NOT NULL AND identifier != ''
      ORDER BY identifier ASC
    ]])
  else
    users = MySQL.query.await([[
      SELECT identifier, firstname, lastname, accounts, job, job_grade
      FROM users
      WHERE identifier IS NOT NULL AND identifier != ''
      ORDER BY identifier ASC
    ]])
  end

  local function asStr(v)
    return tostring(v or 0)
  end

  local function capSort(v)
    local n = tonumber(v) or 0
    if n > 9e15 then n = 9e15 end
    if n < 0 then n = 0 end
    return n
  end

  local list = {}
  for _, u in ipairs(users or {}) do
    local identifier = u.identifier
    local bank, esxMoney, black = parseAccounts(u.accounts)

    local displayName
    if UsersHasNameColumn and u.name and u.name ~= '' then
      displayName = u.name
    else
      local fn = u.firstname or ''
      local ln = u.lastname or ''
      displayName = (fn .. ' ' .. ln):gsub('^%s*(.-)%s*$', '%1')
    end
    if not displayName or displayName == '' then displayName = identifier end

    local o = online[identifier]
    local invMoney = (Config.ShowOxInventoryMoney and (oxMoney[identifier] or 0)) or 0
    local cashValue = esxMoney
    if Config.CashFromOxInventory then
      cashValue = oxMoney[identifier] or 0
    end

    table.insert(list, {
      identifier = identifier,
      name = (o and o.name) or displayName,
      online = o and true or false,
      src = o and o.src or nil,
      group = o and o.group or nil,
      job = (o and o.job) or u.job or 'unknown',

      bank = asStr(bank),
      cash = asStr(cashValue),
      black_money = asStr(black),
      inv_money = asStr(invMoney),

      vehicles = tonumber(vehicles[identifier] or 0) or 0,

      sort_bank = capSort(bank),
      sort_cash = capSort(cashValue),
      sort_black = capSort(black),
      sort_inv = capSort(invMoney)
    })
  end

  return list
end

local function clampAmount(n)
  n = tonumber(n) or 0
  if n < 0 then n = 0 end
  if Config.MaxEditAmount and n > Config.MaxEditAmount then n = Config.MaxEditAmount end
  return math.floor(n)
end

local function findOnlineByIdentifier(identifier)
  for _, src in ipairs(GetPlayers()) do
    local x = ESX.GetPlayerFromId(tonumber(src))
    if x and x.identifier == identifier then
      return x
    end
  end
  return nil
end

local function editESXAccount(identifier, account, action, amount)
  amount = clampAmount(amount)

  local xTarget = findOnlineByIdentifier(identifier)
  if xTarget then
    local cur = (xTarget.getAccount(account) and xTarget.getAccount(account).money) or 0
    local newVal = cur

    if action == 'set' then
      newVal = amount
    elseif action == 'add' then
      newVal = cur + amount
    elseif action == 'remove' then
      newVal = math.max(0, cur - amount)
    end

    xTarget.setAccountMoney(account, newVal)
    return true
  end

  local row = MySQL.single.await([[
    SELECT accounts FROM users WHERE identifier = ? LIMIT 1
  ]], { identifier })

  if not row or not row.accounts then return false end

  local bank, money, black = parseAccounts(row.accounts)
  local cur = 0
  if account == 'bank' then cur = bank
  elseif account == 'money' then cur = money
  elseif account == 'black_money' then cur = black end

  local newVal = cur
  if action == 'set' then
    newVal = amount
  elseif action == 'add' then
    newVal = cur + amount
  elseif action == 'remove' then
    newVal = math.max(0, cur - amount)
  end

  local newAccounts = setAccountInJson(row.accounts, account, newVal)
  MySQL.update.await([[
    UPDATE users SET accounts = ? WHERE identifier = ?
  ]], { newAccounts, identifier })

  return true
end

local function removeOxCash(identifier, amount)
  amount = clampAmount(amount)
  if amount <= 0 then return true end

  local xTarget = findOnlineByIdentifier(identifier)
  if xTarget and exports.ox_inventory then
    exports.ox_inventory:RemoveItem(xTarget.source, Config.OxCashItem, amount)
    return true
  end

  return oxRemoveCashOffline(identifier, Config.OxCashItem, amount)
end

RegisterNetEvent('domas_economy:openRequest', function()
  local src = source
  if not isAllowed(src) then
    TriggerClientEvent('esx:showNotification', src, 'No permission.')
    return
  end

  local tok, ts = makeToken(src)
  local xPlayer = ESX.GetPlayerFromId(src)

  local me = {
    name = GetPlayerName(src) or (xPlayer and xPlayer.getName and xPlayer.getName()) or 'Admin',
    group = xPlayer and xPlayer.getGroup and xPlayer.getGroup() or 'admin'
  }

  TriggerClientEvent('domas_economy:openUI', src, {
    token = tok,
    ts = ts,
    me = me,
    players = buildPlayersList(),
    cashFromOx = Config.CashFromOxInventory,
    oxCashItem = Config.OxCashItem
  })
end)

RegisterNetEvent('domas_economy:refresh', function(token)
  local src = source
  if not isAllowed(src) then return end
  if not checkToken(src, token) then return end

  TriggerClientEvent('domas_economy:updatePlayers', src, {
    ts = os.time(),
    players = buildPlayersList()
  })
end)

RegisterNetEvent('domas_economy:editMoney', function(token, targetIdentifier, account, action, amount)
  local src = source
  if not isAllowed(src) then return end
  if not checkToken(src, token) then return end

  if type(targetIdentifier) ~= 'string' or targetIdentifier == '' then return end
  if account ~= 'bank' and account ~= 'money' and account ~= 'black_money' then return end
  if action ~= 'set' and action ~= 'add' and action ~= 'remove' then return end

  local ok = editESXAccount(targetIdentifier, account, action, amount)
  if ok then
    TriggerClientEvent('esx:showNotification', src, 'Updated')
  else
    TriggerClientEvent('esx:showNotification', src, 'Failed')
  end

  TriggerClientEvent('domas_economy:updatePlayers', src, {
    ts = os.time(),
    players = buildPlayersList()
  })
end)

RegisterNetEvent('domas_economy:removeOxCash', function(token, targetIdentifier, amount)
  local src = source
  if not isAllowed(src) then return end
  if not checkToken(src, token) then return end
  if type(targetIdentifier) ~= 'string' or targetIdentifier == '' then return end

  local ok = removeOxCash(targetIdentifier, amount)
  if ok then
    TriggerClientEvent('esx:showNotification', src, 'Removed')
  else
    TriggerClientEvent('esx:showNotification', src, 'Failed')
  end

  TriggerClientEvent('domas_economy:updatePlayers', src, {
    ts = os.time(),
    players = buildPlayersList()
  })
end)
