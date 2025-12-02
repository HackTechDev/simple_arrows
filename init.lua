local ARROW_SPEED = 30        -- vitesse de la flèche
local ARROW_LIFETIME = 5      -- durée de vie max en secondes
local HITS_TO_BREAK = 3       -- nombre de flèches nécessaires pour casser un node
local HIT_MEMORY_TIME = 60    -- en secondes : au-delà, on "oublie" les anciens coups

-- Table qui garde le nombre de coups par position de node
-- key = minetest.pos_to_string(pos)
local node_hits = {}

-- Fonction : enregistre un coup sur un node, et renvoie true si on doit le casser
local function register_node_hit(pos)
    local key = minetest.pos_to_string(pos)
    local time = minetest.get_gametime()

    local data = node_hits[key]

    if data then
        -- Si les coups sont trop vieux, on repart de zéro
        if time - data.last_time > HIT_MEMORY_TIME then
            data.count = 0
        end
        data.count = data.count + 1
        data.last_time = time
    else
        data = {
            count = 1,
            last_time = time,
        }
        node_hits[key] = data
    end

    -- Si on a atteint le nombre de coups requis → on casse et on nettoie l’entrée
    if data.count >= HITS_TO_BREAK then
        node_hits[key] = nil
        return true
    end

    return false
end

-------------------------------------------------
-- Effets visuels/sonores à chaque impact
-------------------------------------------------
local function spawn_impact_effects(pos, node_name)
    local def = minetest.registered_nodes[node_name]

    -- Choix de la texture des particules : on essaie de prendre celle du node
    local texture = "default_stone.png"
    if def and def.tiles and def.tiles[1] then
        if type(def.tiles[1]) == "table" then
            texture = def.tiles[1].name or texture
        elseif type(def.tiles[1]) == "string" then
            texture = def.tiles[1]
        end
    end

    -- Particules
    minetest.add_particlespawner({
        amount = 10,
        time = 0.1,
        minpos = vector.subtract(pos, 0.1),
        maxpos = vector.add(pos, 0.1),
        minvel = {x=-1, y=1, z=-1},
        maxvel = {x=1, y=2, z=1},
        minacc = {x=0, y=-9.8, z=0},
        maxacc = {x=0, y=-9.8, z=0},
        minexptime = 0.2,
        maxexptime = 0.6,
        minsize = 1,
        maxsize = 2,
        texture = texture,
        glow = 0,
    })

    -- Son : si le node a un son "dug", on l’utilise, sinon un son par défaut
    local sound = "default_dig_crumbly"
    if def and def.sounds and def.sounds.dug then
        sound = def.sounds.dug
    end

    minetest.sound_play(sound, {
        pos = pos,
        max_hear_distance = 16,
        gain = 0.5,
    })
end

-----------------------
-- Entité de la flèche
-----------------------
minetest.register_entity("simple_arrows:arrow_entity", {
    initial_properties = {
        physical = false,
        collide_with_objects = false,
        collisionbox = {0, 0, 0, 0, 0, 0},
        visual = "wielditem",
        visual_size = {x = 0.2, y = 0.2},
        textures = {"default:stick"}, -- simple visuel, tu peux mettre une vraie texture
    },

    shooter = nil,
    timer = 0,

    on_step = function(self, dtime)
        self.timer = self.timer + dtime
        if self.timer > ARROW_LIFETIME then
            self.object:remove()
            return
        end

        local pos = self.object:get_pos()
        local vel = self.object:get_velocity()
        if not pos or not vel then
            self.object:remove()
            return
        end

        -- Position de la prochaine étape
        local next_pos = vector.add(pos, vector.multiply(vel, dtime))

        -- Raycast entre pos et next_pos pour détecter le premier node
        local ray = minetest.raycast(pos, next_pos, false, false)
        for pointed_thing in ray do
            if pointed_thing.type == "node" then
                local node_pos = pointed_thing.under
                local node = minetest.get_node(node_pos)

                -- Ignore l'air et l'ignore
                if node.name ~= "air" and node.name ~= "ignore" then
                    local pname = self.shooter or ""

                    -- Effets d'impact à chaque flèche qui touche
                    spawn_impact_effects(node_pos, node.name)

                    -- Enregistre le coup
                    local should_break = register_node_hit(node_pos)

                    if should_break then
                        -- Respecte la protection : si protégé, on ne casse pas le node
                        if not minetest.is_protected(node_pos, pname) then
                            minetest.remove_node(node_pos)
                        end
                        -- (Sinon, la flèche est perdue mais le compteur reset quand même)
                    end

                    self.object:remove()
                    return
                end
            end
        end

        -- Déplace l'entité
        self.object:set_pos(next_pos)
    end,
})

-----------------------
-- Objet "flèche"
-----------------------
minetest.register_craftitem("simple_arrows:arrow", {
    description = "Flèche simple",
    inventory_image = "default_stick.png", -- utilise la texture du bâton
})

-----------------------
-- Arc
-----------------------
minetest.register_tool("simple_arrows:bow", {
    description = "Arc simple",
    inventory_image = "default_stick.png^[transformR90", -- placeholder
    stack_max = 1,

    on_use = function(itemstack, user, pointed_thing)
        if not user or not user:is_player() then
            return itemstack
        end

        local inv = user:get_inventory()
        if not inv:contains_item("main", "simple_arrows:arrow") then
            -- pas de flèche
            minetest.chat_send_player(user:get_player_name(), "Tu n'as plus de flèches !")
            return itemstack
        end

        -- Retire une flèche de l'inventaire
        inv:remove_item("main", "simple_arrows:arrow")

        -- Position de départ : devant les yeux du joueur
        local pos = user:get_pos()
        local eye_height = user:get_properties().eye_height or 1.5
        pos.y = pos.y + eye_height

        local dir = user:get_look_dir()
        local start_pos = vector.add(pos, vector.multiply(dir, 1.5))

        local obj = minetest.add_entity(start_pos, "simple_arrows:arrow_entity")
        if obj then
            obj:set_velocity(vector.multiply(dir, ARROW_SPEED))
            obj:set_acceleration({x = 0, y = 0, z = 0}) -- Ligne droite
            local luaent = obj:get_luaentity()
            if luaent then
                luaent.shooter = user:get_player_name()
            end
        end

        return itemstack
    end,
})

-----------------------
-- Crafts simples
-----------------------
minetest.register_craft({
    output = "simple_arrows:bow",
    recipe = {
        {"", "default:stick", "default:string"},
        {"default:stick", "", "default:string"},
        {"", "default:stick", "default:string"},
    }
})

minetest.register_craft({
    output = "simple_arrows:arrow 4",
    recipe = {
        {"default:flint"},
        {"default:stick"},
        {"default:stick"},
    }
})

