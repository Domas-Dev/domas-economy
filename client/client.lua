local ESX = exports['es_extended']:getSharedObject()

local uiOpen = false
local token = nil

local isHoldingTablet = false
local tabletObject = nil

local ANIM_DICT = 'amb@world_human_tourist_map@male@base'
local ANIM_NAME = 'base'
local TABLET_MODEL = `prop_cs_tablet`

local function loadAnimDict(dict)
  RequestAnimDict(dict)
  local timeout = 0
  while not HasAnimDictLoaded(dict) and timeout < 100 do
    Wait(10)
    timeout = timeout + 1
  end
  return HasAnimDictLoaded(dict)
end

local function loadModel(model)
  RequestModel(model)
  local timeout = 0
  while not HasModelLoaded(model) and timeout < 100 do
    Wait(10)
    timeout = timeout + 1
  end
  return HasModelLoaded(model)
end

local function startTablet()
  if isHoldingTablet then return end
  if not loadAnimDict(ANIM_DICT) then return end
  if not loadModel(TABLET_MODEL) then return end

  local ped = PlayerPedId()
  tabletObject = CreateObject(TABLET_MODEL, GetEntityCoords(ped), true, true, true)
  SetEntityCollision(tabletObject, false, true)

  AttachEntityToEntity(
    tabletObject,
    ped,
    GetPedBoneIndex(ped, 28422),
    0.0, 0.0, 0.03,
    0.0, 0.0, 0.0,
    true, true, false, true, 1, true
  )

  TaskPlayAnim(ped, ANIM_DICT, ANIM_NAME, 8.0, -8.0, -1, 50, 0, false, false, false)
  isHoldingTablet = true
end

local function stopTablet()
  if not isHoldingTablet then return end

  local ped = PlayerPedId()
  ClearPedSecondaryTask(ped)
  StopAnimTask(ped, ANIM_DICT, ANIM_NAME, 1.0)

  if tabletObject and DoesEntityExist(tabletObject) then
    DeleteEntity(tabletObject)
  end

  tabletObject = nil
  isHoldingTablet = false
end

local function SetUI(state)
  uiOpen = state
  SetNuiFocus(state, state)
  SetNuiFocusKeepInput(state)

  if state then
    startTablet()
  else
    stopTablet()
  end

  SendNUIMessage({ type = 'setVisible', visible = state })
end

CreateThread(function()
  while true do
    Wait(500)
    if uiOpen then
      local ped = PlayerPedId()
      if not IsEntityPlayingAnim(ped, ANIM_DICT, ANIM_NAME, 3) then
        TaskPlayAnim(ped, ANIM_DICT, ANIM_NAME, 8.0, -8.0, -1, 50, 0, false, false, false)
      end
    end
  end
end)

RegisterCommand(Config.Command, function()
  TriggerServerEvent('domas_economy:openRequest')
end, false)

RegisterNetEvent('domas_economy:openUI', function(payload)
  token = payload.token
  SetUI(true)

  SendNUIMessage({
    type = 'init',
    token = payload.token,
    me = payload.me,
    players = payload.players,
    ts = payload.ts,
    cashFromOx = payload.cashFromOx,
    oxCashItem = payload.oxCashItem
  })
end)

RegisterNetEvent('domas_economy:updatePlayers', function(payload)
  if not uiOpen then return end
  SendNUIMessage({
    type = 'updatePlayers',
    players = payload.players,
    ts = payload.ts
  })
end)

RegisterNUICallback('close', function(_, cb)
  SetUI(false)
  cb(true)
end)

RegisterNUICallback('refresh', function(_, cb)
  if not token then cb(false) return end
  TriggerServerEvent('domas_economy:refresh', token)
  cb(true)
end)

RegisterNUICallback('copyIdentifier', function(data, cb)
  if data and data.text then
    ESX.ShowNotification(('Identifier: ~y~%s~s~'):format(data.text))
  end
  cb(true)
end)

RegisterNUICallback('editMoney', function(data, cb)
  if not token then cb(false) return end
  if not data or not data.identifier or not data.account or not data.action then cb(false) return end
  local amount = tonumber(data.amount or 0) or 0
  TriggerServerEvent('domas_economy:editMoney', token, data.identifier, data.account, data.action, amount)
  cb(true)
end)

RegisterNUICallback('removeOxCash', function(data, cb)
  if not token then cb(false) return end
  if not data or not data.identifier then cb(false) return end
  local amount = tonumber(data.amount or 0) or 0
  TriggerServerEvent('domas_economy:removeOxCash', token, data.identifier, amount)
  cb(true)
end)

AddEventHandler('onResourceStop', function(res)
  if res == GetCurrentResourceName() then
    if uiOpen then
      SetUI(false)
    else
      stopTablet()
    end
  end
end)
