-- Места игроков: цвета TTS из data/layout.json.
Seats = {}

-- Имя для лога: ник Steam, если место занято, иначе название цвета
function Seats.name(color)
  local p = S.players[color]
  if p and p.name then return p.name end
  local pl = Player[color]
  if pl and pl.seated and pl.steam_name and pl.steam_name ~= "" then
    return pl.steam_name
  end
  local seat = Data.seat[color]
  return seat and seat.name or color
end

-- Цвета мест, за которыми сейчас сидят игроки (по порядку мест)
function Seats.seated()
  local out = {}
  for _, s in ipairs(Data.seats) do
    local pl = Player[s.color]
    if pl and pl.seated then table.insert(out, s.color) end
  end
  return out
end

-- Сообщение одному игроку
function Seats.tell(player, text)
  if player and player.broadcast then
    player.broadcast(text, {1, 0.85, 0.6})
  else
    broadcastToAll(text, {1, 0.85, 0.6})
  end
end
