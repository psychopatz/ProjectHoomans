-- Consolidated ProjectHoomans domain test suite: presence_body/presence_body_kilo (18 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("presence_body.presence_body_kilo", function()
    T.test("unified_authority_presentation_characterization", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "client" },
        })

        -- This characterization started by recording that the native presentation
        -- adapter projected only `text`. The current presentation contract closes that observed split by
        -- normalizing the already-selected `resolvedText` field; keep the assertion
        -- here as a regression against the original authority defect.
        PNC = {
            SemanticSpeechPresentationInternal = {
                Clean = function(value, fallback)
                    value = tostring(value or "")
                    return value ~= "" and value or fallback
                end,
                FirstBoolean = function(first, second)
                    if first ~= nil then return first end
                    return second
                end,
                PlayerUUID = function() return "player-presentation" end,
            },
        }

        T.load(
            "ProjectHoomans",
            "client",
            "PNC/Conversation/PNC_SemanticSpeechPresentation_Receive_Payload.lua"
        )

        local payload = PNC.SemanticSpeechPresentationInternal.BuildReceivePayload({
            ambientFlavor = {
                flavorID = "semantic.combat.reaction.kill_witness_practical_01",
                resolvedText = "The semantic selection was made here.",
                responsePlanID = "semantic.combat.reaction.plan",
                realizationID = "semantic.combat.reaction.variant",
            },
            sourceOverrides = {},
            presentationOverrides = {},
            context = {},
            speaker = { fullName = "Mara" },
            eventID = "event:presentation:resolved-text",
            npcID = "npc-presentation",
            role = "neutral",
            relationshipState = "neutral",
            relationshipTier = "reserved",
            eventType = "zombie_kill_witnessed",
        })

        T.equal(payload.text, "The semantic selection was made here.",
            "resolvedText is projected into the native payload")
        T.equal(payload.flavorID, "semantic.combat.reaction.kill_witness_practical_01",
            "the presentation alias remains available without owning semantic text")
        T.equal(payload.responsePlanID, "semantic.combat.reaction.plan",
            "semantic provenance already crossed the presentation boundary")
        T.equal(payload.realizationID, "semantic.combat.reaction.variant",
            "semantic realization provenance already crossed the presentation boundary")
    end)

    T.test("unified_disposition_projection", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
        })

        local records = {}
        PNC = {
            Semantics = {},
            Registry = {
                Get = function(id) return records[tostring(id or "")] end,
            },
            EntityRef = {
                ForNPC = function(id) return "npc:" .. tostring(id) end,
            },
        }

        -- Stub minimal provider dependencies for GeneratedAffordanceProvider
        package.loaded["PNC/ConvoEngine/UtterancePlan"] = {
            New = function(spec) return spec end,
            Realize = function(plan)
                return { text = tostring(plan.strategy or plan.dialogueAct or "ok") }
            end,
        }
        package.loaded["PNC/ConvoEngine/Interaction/Providers"] = {
            EvidenceQueryForStimulus = function() return nil end,
            QueryEvidence = function()
                return { rows = { { relation = "test", confidence = 1 } } }
            end,
        }
        package.loaded["PNC/Semantics/PNC_SemanticPragmaticResolver"] = {
            ResolveEvidence = function()
                return { status = "resolved", confidence = 1 }
            end,
        }
        package.loaded["PNC/ConvoEngine/Interaction/Stimulus"] = {
            FromIR = function(ir)
                local output = {}
                for key, value in pairs(ir or {}) do output[key] = value end
                output.type = output.type or "DIALOGUE"
                return output
            end,
        }
        package.loaded["PNC/ConvoEngine/Interaction/Relations"] = {
            ContextualActs = function() return {} end,
            GetAct = function() return nil end,
        }

        local Projection = T.load(
            "ProjectHoomans", "shared",
            "PNC/ConvoEngine/DispositionProjection.lua"
        )
        local Adapter = T.load(
            "ProjectHoomans", "shared",
            "PNC/ConvoEngine/Interaction/ActorAdapter_ProjectHoomans.lua"
        )
        local ChoicePolicy = T.load(
            "ProjectHoomans", "shared",
            "PNC/ConvoEngine/Social/ChoicePolicy.lua"
        )
        local AffordanceResponder = T.load(
            "ProjectHoomans", "shared",
            "PNC/ConvoEngine/Suggestions/AffordanceResponder.lua"
        )
        local AffordanceProvider = T.load(
            "ProjectHoomans", "shared",
            "PNC/ConvoEngine/Suggestions/GeneratedAffordanceProvider.lua"
        )

        -- 1. Same trait set + different identity seeds -> different resolved tendencies
        local seedA = Projection.Resolve({
            id = "stub-seed-a",
            identitySeed = 104729,
            traits = { Brave = true },
        })
        local seedB = Projection.Resolve({
            id = "stub-seed-b",
            identitySeed = 891347,
            traits = { Brave = true },
        })
        local differs = seedA.baseDisposition.bravery ~= seedB.baseDisposition.bravery
            or seedA.baseDisposition.aggression ~= seedB.baseDisposition.aggression
            or seedA.baseDisposition.compassion ~= seedB.baseDisposition.compassion
            or seedA.baseDisposition.sociability ~= seedB.baseDisposition.sociability
        T.truthy(differs,
            "same trait set with different identity seeds yields distinct tendencies")

        -- 2. High numeric bravery/confidence WITHOUT literal Brave trait scores courageous
        --    choices and unlocks CALL_BLUFF
        local numericBraveActor = {
            id = "npc-numeric-brave",
            capabilities = { speech = true },
            personality = {
                bravery = 0.85,
                confidence = 0.85,
                aggression = 0.60,
                compassion = 0.45,
                sociability = 0.50,
                forgiveness = 0.40,
                materialism = 0.50,
                loyalty = 0.60,
            },
            traits = {},
        }
        local numericBraveResolved = Projection.Resolve(numericBraveActor)
        T.equal(numericBraveResolved.styleProfile, "brave",
            "high numeric bravery/confidence resolves brave style without Brave trait")

        local frontier = {
            { id = "generated.call_bluff", strategy = "CALL_BLUFF", stance = "NEGATIVE",
              eligibility = { allowed = true, status = "allowed" } },
            { id = "generated.apologize", strategy = "APOLOGIZE", stance = "POSITIVE",
              eligibility = { allowed = true, status = "allowed" } },
        }
        local numericBraveChoice = ChoicePolicy.Select(frontier, {
            motive = "DISPUTE",
            relevance = 0.9,
            responderProjection = {
                actor = numericBraveActor,
                relationship = { approval = -0.3, respect = -0.2 },
            },
        })
        T.equal(numericBraveChoice.selected.strategy, "CALL_BLUFF",
            "high numeric bravery/confidence selects courageous choice without Brave trait")

        local hostileContext = {
            affordanceRecipientRef = "npc-target",
            dialogueIR = {
                intent = "THREATEN",
                speechAct = "THREATEN",
                subject = "RECIPIENT",
                extensions = { socialFeatures = { hostility = 0.9 } },
            },
        }
        local numericBraveRows = AffordanceProvider.collectForResponder(hostileContext, {
            actorID = "npc-numeric-brave",
            turnSpeaker = "npc-numeric-brave",
            name = "Numeric Brave",
            personality = numericBraveActor.personality,
            traits = {},
            visibility = "semantic",
        })
        local byStrategy = {}
        for _, row in ipairs(numericBraveRows) do byStrategy[row.strategy] = row end
        T.truthy(byStrategy.CALL_BLUFF,
            "high numeric bravery/confidence unlocks CALL_BLUFF without Brave trait")
        T.equal(byStrategy.CALL_BLUFF.contextReason, "responder_disposition:courage",
            "numeric disposition unlock reports disposition provenance")

        -- High numeric compassion without Kind/Empathetic trait unlocks COMFORT
        local numericKindRows = AffordanceProvider.collectForResponder(hostileContext, {
            actorID = "npc-numeric-kind",
            turnSpeaker = "npc-numeric-kind",
            name = "Numeric Kind",
            personality = { compassion = 0.80, sociability = 0.65, bravery = 0.45 },
            traits = {},
            visibility = "semantic",
        })
        local kindByStrategy = {}
        for _, row in ipairs(numericKindRows) do kindByStrategy[row.strategy] = row end
        T.truthy(kindByStrategy.COMFORT,
            "high numeric compassion unlocks COMFORT without Kind/Empathetic trait")
        T.equal(kindByStrategy.COMFORT.contextReason, "responder_disposition:compassion",
            "numeric compassion unlock reports disposition provenance")

        -- 3. Literal Brave trait does NOT force brave behavior when profile/context disagrees
        local braveTraitLowProfile = {
            id = "npc-brave-low-profile",
            capabilities = { speech = true },
            social = {
                personality = {
                    bravery = 0.30,
                    confidence = 0.28,
                    aggression = 0.25,
                    compassion = 0.55,
                    sociability = 0.45,
                    forgiveness = 0.60,
                },
            },
            traits = { Brave = true, Desensitized = true },
        }
        local lowProfileResolved = Projection.Resolve(braveTraitLowProfile)
        T.equal(lowProfileResolved.styleProfile, "shaken",
            "literal Brave trait cannot override low resolved numeric profile")
        local lowProfileRows = AffordanceProvider.collectForResponder(hostileContext, {
            actorID = "npc-brave-low-profile",
            turnSpeaker = "npc-brave-low-profile",
            name = "Shaken Veteran",
            social = braveTraitLowProfile.social,
            traits = braveTraitLowProfile.traits,
            visibility = "semantic",
        })
        local lowProfileByStrategy = {}
        for _, row in ipairs(lowProfileRows) do lowProfileByStrategy[row.strategy] = row end
        T.equal(lowProfileByStrategy.CALL_BLUFF, nil,
            "Brave trait does not unlock CALL_BLUFF when resolved profile is low")

        -- High panic + griefStress overrides bare Brave trait too
        local panickedBraveRows = AffordanceProvider.collectForResponder(hostileContext, {
            actorID = "npc-brave-panicked",
            turnSpeaker = "npc-brave-panicked",
            name = "Panicked Brave",
            traits = { Brave = true },
            condition = { panic = 85 },
            temporaryDemeanor = { griefStress = 35, confidencePressure = 25 },
            visibility = "semantic",
        })
        local panickedByStrategy = {}
        for _, row in ipairs(panickedBraveRows) do panickedByStrategy[row.strategy] = row end
        T.equal(panickedByStrategy.CALL_BLUFF, nil,
            "Brave trait does not unlock CALL_BLUFF under high panic and grief")
        local panickedDisp = AffordanceResponder.EffectiveDisposition({
            affordanceResponder = {
                actorID = "npc-brave-panicked",
                traits = { Brave = true },
                condition = { panic = 85 },
                temporaryDemeanor = { griefStress = 35, confidencePressure = 25 },
            },
        })
        T.equal(
            Projection.ResolveStyle(panickedDisp, { panic = 85 }),
            "shaken",
            "panicked and grieving Brave actor resolves shaken style"
        )

        -- 4. No trait double-counting when numeric personality already exists
        local baseProfile = {
            bravery = 0.60,
            confidence = 0.60,
            aggression = 0.55,
            compassion = 0.50,
            sociability = 0.50,
            forgiveness = 0.50,
            materialism = 0.50,
            loyalty = 0.50,
        }
        local withoutTraits = {
            id = "npc-no-traits",
            capabilities = { speech = true },
            social = { personality = baseProfile },
            traits = {},
        }
        local withTraits = {
            id = "npc-with-traits",
            capabilities = { speech = true },
            social = { personality = baseProfile },
            traits = { Brave = true, Desensitized = true, Kind = true, Empathetic = true },
        }
        local rWithout = Projection.Resolve(withoutTraits)
        local rWith = Projection.Resolve(withTraits)
        T.equal(rWith.baseDisposition.bravery, rWithout.baseDisposition.bravery,
            "Brave trait is not double-counted onto existing numeric bravery")
        T.equal(rWith.baseDisposition.compassion, rWithout.baseDisposition.compassion,
            "Kind/Empathetic traits are not double-counted onto existing numeric compassion")
        local cWithout = ChoicePolicy.Select(frontier, {
            motive = "REACT",
            relevance = 0.8,
            responderProjection = { actor = withoutTraits, relationship = {} },
        })
        local cWith = ChoicePolicy.Select(frontier, {
            motive = "REACT",
            relevance = 0.8,
            responderProjection = { actor = withTraits, relationship = {} },
        })
        T.equal(cWith.selectedScore, cWithout.selectedScore,
            "ChoicePolicy produces identical scores without trait double-counting")

        -- 5. Temporary demeanor modulates effectiveDisposition without mutating
        --    baseDisposition or stored social.personality, and integrates in ActorAdapter
        local npcRecord = {
            id = "npc-demeanor-test",
            alive = true,
            social = {
                personality = {
                    bravery = 0.78,
                    aggression = 0.35,
                    compassion = 0.70,
                    sociability = 0.60,
                    forgiveness = 0.65,
                    materialism = 0.40,
                    loyalty = 0.80,
                },
            },
            npcTraits = { pnc_veteran = true },
            conditionStats = { panic = 10, stress = 0.1 },
            needs = { hunger = 0.1, thirst = 0.1, fatigue = 0.1 },
            runtime = {
                temporaryDemeanor = {
                    vigilanceFear = 40,
                    griefStress = 30,
                    confidencePressure = 30,
                    scarcityAnxiety = 20,
                },
            },
        }
        records["npc-demeanor-test"] = npcRecord

        local adapted = Adapter.ProjectActor(npcRecord)
        T.truthy(adapted ~= nil, "ActorAdapter projects managed NPC record")
        T.truthy(type(adapted.baseDisposition) == "table",
            "ActorAdapter attaches baseDisposition")
        T.truthy(type(adapted.temporaryDemeanor) == "table",
            "ActorAdapter attaches temporaryDemeanor")
        T.truthy(type(adapted.effectiveDisposition) == "table",
            "ActorAdapter attaches effectiveDisposition")
        T.equal(adapted.baseDisposition.bravery, 78,
            "baseDisposition retains canonical 0..100 personality without trait double-count")
        T.truthy(adapted.effectiveDisposition.bravery < adapted.baseDisposition.bravery,
            "temporaryDemeanor reduces effective bravery")
        T.truthy(adapted.effectiveDisposition.confidence < adapted.baseDisposition.confidence,
            "temporaryDemeanor reduces effective confidence")
        T.truthy(adapted.effectiveDisposition.materialism > adapted.baseDisposition.materialism,
            "scarcityAnxiety raises effective materialism")
        T.equal(adapted.dispositionStyle, "shaken",
            "ActorAdapter exposes unified dispositionStyle")
        T.equal(npcRecord.social.personality.bravery, 0.78,
            "stored social.personality.bravery remains unmutated")
        T.equal(npcRecord.social.personality.materialism, 0.40,
            "stored social.personality.materialism remains unmutated")
        T.equal(npcRecord.social.personality.confidence, nil,
            "stored social.personality receives no injected fields")

        -- 6. Kahlua2 safety check on DispositionProjection.lua
        local dispSource = T.read(
            "ProjectHoomans", "shared",
            "PNC/ConvoEngine/DispositionProjection.lua"
        )
        T.falsy(string.find(dispSource, "pcall(", 1, true),
            "DispositionProjection uses zero pcall")
        T.falsy(string.find(dispSource, "Events.OnTick", 1, true),
            "DispositionProjection uses zero OnTick hooks")
        T.falsy(string.find(dispSource, "ModData", 1, true),
            "DispositionProjection performs zero ModData persistence")
        T.falsy(string.find(dispSource, "next(", 1, true),
            "DispositionProjection avoids Kahlua2-unsafe next()")
    end)

    T.test("unified_object_registry", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "server" },
            { "ProjectHoomans", "shared" },
            { "PsychopatzCore", "shared" },
        })

        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
        }

        local now = 1000
        local getObjectsCalls = 0
        local reservations = {}

        local radioObj = { kind = "radio", id = "radio-1" }
        local faucetObj = { kind = "faucet", id = "sink-1" }

        local room = {}
        local roomDef = {
            getIDString = function() return "den-1" end,
            getName = function() return "livingroom" end,
            getX = function() return 10 end,
            getY = function() return 10 end,
            getX2 = function() return 14 end,
            getY2 = function() return 14 end,
            getZ = function() return 0 end,
        }
        local building = {
            getID = function() return "bldg-den" end,
            getDef = function()
                return { getIDString = function() return "bldg-den" end }
            end,
        }

        local roomSquares = {}
        local grid = {}
        for x = 10, 13 do
            for y = 10, 13 do
                local objs = {}
                if x == 11 and y == 11 then objs = { radioObj }
                elseif x == 12 and y == 12 then objs = { faucetObj }
                end
                local sq = {
                    getX = function() return x end,
                    getY = function() return y end,
                    getZ = function() return 0 end,
                    getRoom = function() return room end,
                    isInARoom = function() return true end,
                    isFree = function() return #objs == 0 end,
                    getObjects = function()
                        getObjectsCalls = getObjectsCalls + 1
                        return objs
                    end,
                }
                roomSquares[#roomSquares + 1] = sq
                grid[tostring(x) .. ":" .. tostring(y)] = sq
            end
        end
        room.getRoomDef = function() return roomDef end
        room.getBuilding = function() return building end
        room.getSquares = function() return roomSquares end
        room.getFreeTile = function() return roomSquares[1] end

        local cell = {
            getGridSquare = function(_, x, y)
                return grid[tostring(math.floor(x)) .. ":" .. tostring(math.floor(y))]
            end,
        }
        getCell = function() return cell end

        PNC = {
            Const = {
                ORDER_CAMP = "camp",
                CAMP_RADIUS = 3,
                CAMP_RESOURCE_RADIUS = 12,
                CAMP_RESOURCE_MAX = 32,
                CAMP_RESOURCE_SCAN_SQUARES_PER_TICK = 64,
            },
            Core = { Now = function() return now end },
            Registry = {
                MarkDirty = function() end,
                Get = function() return nil end,
                GetLiveZombie = function() return nil end,
            },
            NearbyWaterService = {
                IsCleanFaucet = function(obj) return obj and obj.kind == "faucet" end,
                IsFillableFaucet = function() return true end,
            },
            NearbyResourceLocator = {
                ObjectKeyFor = function(obj) return "faucet:" .. tostring(obj.id) end,
            },
            FacilityReservations = {
                IsReserved = function(_, key) return reservations[key] == true end,
                ReserveResource = function(_, resource)
                    reservations[resource.resourceKey] = true
                    return true, { id = "res:" .. tostring(resource.resourceKey) }
                end,
            },
        }

        local Geometry = T.load("ProjectHoomans", "shared",
            "PNC/Semantics/PNC_SemanticCampSiteGeometry.lua")
        PNC.Semantics.CampSiteGeometry = Geometry

        local Resources = T.load("ProjectHoomans", "server",
            "PNC/Settlement/PNC_FacilityResources.lua")

        -- 1. Built-in object modules are all registered in one canonical registry.
        T.truthy(Resources.GetDetector("bed"), "bed detector registered")
        T.truthy(Resources.GetDetector("sofa"), "sofa detector registered")
        T.truthy(Resources.GetDetector("seat"), "seat detector registered")
        T.truthy(Resources.GetDetector("faucet"), "faucet detector registered")
        T.equal(#Resources.ListByCapability("sleep"), 2,
            "sleep capability lists bed and sofa detectors")
        T.equal(#Resources.ListByCapability("living"), 1,
            "living capability lists seat detector")
        T.equal(#Resources.ListByCapability("survival.drink.world"), 1,
            "water capability lists faucet detector")

        -- 2. Registering a brand-new object module requires zero core service edits.
        local okReg = Resources.Register("radio", {
            resourceKind = "entertainment_device",
            capability = "entertainment",
            role = "leisure.radio",
            exclusive = false,
            matches = function(_, obj) return obj and obj.kind == "radio" end,
            describe = function(sq, obj)
                return {
                    resourceKey = "radio:" .. tostring(obj.id),
                    x = sq:getX() + 0.5,
                    y = sq:getY() + 0.5,
                    z = sq:getZ(),
                    priority = 80,
                }
            end,
        })
        T.equal(okReg, true, "custom object module registers cleanly")
        T.equal(#Resources.ListByCapability("entertainment"), 1,
            "custom capability is indexed immediately")

        local CampResources = T.load("ProjectHoomans", "server",
            "PNC/World/CampResourceService/PNC_CampResourceService.lua")

        local npc = {
            id = "npc-mod",
            alive = true,
            x = 11.5,
            y = 11.5,
            z = 0,
            runtime = {},
            orderSpec = {
                kind = "camp",
                campId = "camp:modular:1",
                scope = "room",
                siteScope = "room",
                siteID = "room:bldg-den:den-1",
                roomID = "den-1",
                buildingID = "bldg-den",
                roomBounds = { minX = 10, minY = 10, maxX = 13, maxY = 13, z = 0 },
                x = 11.5,
                y = 11.5,
                z = 0,
                radius = 3,
                resourceRadius = 12,
                placementState = "arrived",
            },
        }

        -- 3. Single-pass room capture discovers both built-in faucet AND custom radio
        --    sharing one object loop across all 5 detectors (instead of 5x loops).
        getObjectsCalls = 0
        local snap = CampResources.Capture(npc, true)
        T.truthy(snap, "unified room capture succeeds")
        T.truthy(getObjectsCalls <= #roomSquares * 2,
            "single-pass InspectSquare avoids per-detector getObjects loops across 5 detectors")

        local radioRes, radioTarget = CampResources.FindByCapability(
            npc, "entertainment", { abstract = true })
        T.truthy(radioRes, "custom object found via generic FindByCapability")
        T.equal(radioRes.resourceKey, "radio:radio-1",
            "custom radio resourceKey preserved")
        T.truthy(radioTarget, "custom object resolves a valid target")

        local acquired = CampResources.AcquireByCapability(
            npc, "entertainment", { abstract = true })
        T.truthy(acquired and acquired.ok,
            "custom object acquired via generic AcquireByCapability")
        T.equal(acquired.capability, "entertainment",
            "acquired payload carries capability")
        T.equal(acquired.resourceKey, "radio:radio-1",
            "acquired payload carries custom resourceKey")

        -- 4. Unregistering the custom object module cleanly removes it.
        T.equal(Resources.Unregister("radio"), true, "custom detector unregisters")
        T.equal(#Resources.ListByCapability("entertainment"), 0,
            "unregistered capability list is empty")
        now = now + 5000
        local snapAfter = CampResources.Capture(npc, true)
        T.truthy(snapAfter, "re-capture after unregister succeeds")
        local missingRadio = CampResources.FindByCapability(
            npc, "entertainment", { abstract = true })
        T.equal(missingRadio, nil,
            "unregistered object type is no longer discovered or returned")
    end)

    T.test("unified_watchdog", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "shared" } })

        local now = 1000
        getWorld = function()
            return {
                getGameMode = function() return "Sandbox" end,
            }
        end

        ZombieIdleState = {
            instance = function() return "idle_state" end,
        }

        PNC = {
            Core = {
                Now = function() return now end,
                IsAuthority = function() return true end,
                LogWarn = function() end,
            },
        }

        T.load("ProjectHoomans", "shared", "PNC/Core/Pathing/PNC_LiveBodyControl.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Visuals/PNC_Animation.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Watchdog/PNC_Watchdog.lua")

        -- Real PZ Build 42 body mock: changeState() changes legacy state only,
        -- while ActionContext stays in "bumped" until BumpAnimFinished==true and
        -- BumpType=="" AND useless==false on the next engine tick.
        local function newBody()
            local state = {
                modData = { PNC_UUID = "npcJarrodpatz_X2I3" },
                vars = {},
                bumpType = "",
                bumpDone = false,
                useless = true,
                actionState = "idle",
                legacyState = "idle_state",
                events = {},
            }
            local body = {
                _s = state,
                getModData = function() return state.modData end,
                getActionStateName = function() return state.actionState end,
                getBumpType = function() return state.bumpType end,
                setBumpType = function(_, v) state.bumpType = tostring(v or "") end,
                setBumpDone = function(_, v) state.bumpDone = v == true end,
                setBumpFall = function() end,
                setVariable = function(_, k, v) state.vars[k] = v end,
                getVariableString = function(_, k) return tostring(state.vars[k] or "") end,
                clearVariable = function(_, k) state.vars[k] = nil end,
                reportEvent = function(_, ev) state.events[#state.events + 1] = ev end,
                changeState = function(_, st) state.legacyState = st end,
                setRunning = function() end,
                setMoving = function() end,
                setSneaking = function() end,
                setWalkType = function() end,
                setSpeedMod = function() end,
                setAnimatingBackwards = function() end,
                setUseless = function(_, v) state.useless = v == true end,
                isUseless = function() return state.useless end,
                setTarget = function() end,
                setTargetSeenTime = function() end,
                setEatBodyTarget = function() end,
                setThumpTarget = function() end,
                clearAggroList = function() end,
                setAttackedBy = function() end,
                setNoTeeth = function() end,
                setZombiesDontAttack = function() end,
                setReanimatedForGrappleOnly = function() end,
            }
            function body:stepActionContext()
                if state.actionState == "bumped"
                    and state.useless == false
                    and state.vars.BumpAnimFinished == true
                then
                    state.actionState = "idle"
                    state.vars.BumpAnimFinished = nil
                end
                if state.actionState == "idle" and state.bumpType ~= "" then
                    state.actionState = "bumped"
                end
            end
            return body
        end

        -- 1. Expired bump lease must hand off to FinishBump instead of stranding bumped.
        local body = newBody()
        local record = { id = "npcJarrodpatz_X2I3", alive = true, runtime = {} }
        PNC.Animation.PlayBump(body, record, "Loot", { leaseUntil = 2000 })
        body._s.actionState = "bumped"
        T.equal(body._s.bumpType, "PNC_Loot", "medical loot bump active")

        now = 2500
        local active = PNC.Animation.IsBumpActionActive(body, now)
        T.falsy(active, "expired lease reports inactive")
        T.equal(body._s.modData.PNC_BumpReleasePending, true,
            "expired lease hands off to PumpBumpRelease")
        T.equal(body._s.vars.BumpAnimFinished, true,
            "expired lease sets BumpAnimFinished")

        -- 2. PumpBumpRelease keeps pumping past hard timeout if ActionContext hasn't stepped yet.
        now = 3300
        local stillReleasing = PNC.Animation.PumpBumpRelease(body, now)
        T.equal(stillReleasing, true, "PumpBumpRelease keeps retrying while still bumped")
        T.equal(body._s.bumpType, "", "hard timeout clears BumpType")
        T.equal(body._s.useless, false, "hard timeout keeps body useful so ActionContext steps")
        body:stepActionContext()
        T.equal(body._s.actionState, "idle", "ActionContext transitions cleanly to idle")
        now = 3350
        T.equal(PNC.Animation.PumpBumpRelease(body, now), false, "release completes once idle")

        -- 3. SuppressZombieState on an orphaned bumped body clears BumpType + sets latches + keeps useful.
        local body2 = newBody()
        body2._s.actionState = "bumped"
        body2._s.bumpType = "PNC_LootLow"
        body2._s.useless = true
        local suppressed = PNC.LiveBodyControl.SuppressZombieState(body2, nil, now, true)
        T.truthy(suppressed, "SuppressZombieState handles bumped")
        T.equal(body2._s.bumpType, "", "SuppressZombieState clears BumpType")
        T.equal(body2._s.vars.BumpAnimFinished, true, "SuppressZombieState sets BumpAnimFinished")
        T.equal(body2._s.useless, false, "SuppressZombieState allows ActionContext tick")
        body2:stepActionContext()
        T.equal(body2._s.actionState, "idle", "orphaned bumped exits to idle on next tick")

        -- 4. Unified Watchdog.AuditActor recovers orphaned bumped pose, selfTreatment, medicalCare, and patient hold.
        local body3 = newBody()
        body3._s.actionState = "bumped"
        body3._s.bumpType = "PNC_Loot"
        local rec3 = { id = "npcJarrodpatz_X2I3", alive = true, runtime = {} }
        T.truthy(PNC.Watchdog.AuditActor(rec3, body3, now), "Watchdog recovers orphaned bumped pose")
        T.equal(body3._s.bumpType, "", "Watchdog cleared orphaned BumpType")
        body3:stepActionContext()
        T.equal(body3._s.actionState, "idle", "Watchdog orphaned bumped exited to idle")

        local recTreat = {
            id = "npcSelf",
            alive = true,
            runtime = {
                tacticalState = "self_bandage",
                selfTreatment = { phase = "bandaging", startedAt = 1000, finishAt = 2000 },
            },
        }
        now = 4000
        T.truthy(PNC.Watchdog.AuditActor(recTreat, newBody(), now),
            "Watchdog recovers expired selfTreatment")
        T.equal(recTreat.runtime.selfTreatment.phase, "idle", "selfTreatment reset to idle")
        T.equal(recTreat.runtime.tacticalState, nil, "selfTreatment tacticalState cleared")

        local recPatient = {
            id = "npcPatient",
            alive = true,
            runtime = {
                receivingMedicalCareBy = "npcGone",
                receivingMedicalCareUntil = 2000,
            },
        }
        PNC.Watchdog.AuditActor(recPatient, newBody(), now)
        T.equal(recPatient.runtime.receivingMedicalCareBy, nil,
            "Watchdog clears expired patient hold")

        -- 5. Unified Task snapshot normalization promotes invalid=true to watchable+forceRecovery.
        local norm = PNC.Watchdog.NormalizeTaskSnapshot(
            { invalid = true, phase = "WAITING" },
            { sourceDomain = "NeedFacility" }
        )
        T.equal(norm.watchable, true, "invalid snapshot becomes watchable")
        T.equal(norm.forceRecovery, true, "invalid snapshot forces recovery")
        T.truthy((PNC.Watchdog.GetDiagnostics().counters.total or 0) >= 3,
            "unified watchdog diagnostics record recoveries")
    end)

    T.test("unique_npc_appearance", function()
        -- uses shared kernel T
        local function deepCopy(value, seen)
            if type(value) ~= "table" then return value end
            seen = seen or {}
            if seen[value] then return seen[value] end
            local output = {}
            seen[value] = output
            for key, child in pairs(value) do
                output[deepCopy(key, seen)] = deepCopy(child, seen)
            end
            return output
        end

        local nativeLocations = {
            ["base:torso1"] = { id = "Torso1" },
            ["base:legs1"] = { id = "Legs1" },
        }
        local exclusivityCalls = {}

        ResourceLocation = {
            of = function(value)
                local raw = tostring(value or "")
                if not string.find(raw, ":", 1, true) then
                    raw = "base:" .. raw
                end
                return { id = string.lower(raw) }
            end,
        }
        ItemBodyLocation = {
            get = function(resource)
                return nativeLocations[resource and resource.id]
            end,
        }
        BodyLocations = {
            getGroup = function()
                return {
                    isExclusive = function(_, first, second)
                        exclusivityCalls[#exclusivityCalls + 1] = {
                            first = first,
                            second = second,
                        }
                        T.equal(type(first), "table",
                            "appearance exclusivity received a non-native first slot")
                        T.equal(type(second), "table",
                            "appearance exclusivity received a non-native second slot")
                        return false
                    end,
                }
            end,
        }

        PNC = {
            Core = { DeepCopy = deepCopy },
            Identity = {},
            Equipment = {
                CreateItem = function(fullType)
                    local locations = {
                        ["Base.Shirt"] = "Torso",
                        ["Base.ShirtNative"] = "Torso1",
                        ["Base.TrousersNative"] = "Legs1",
                        ["Base.Hat"] = "Hat",
                        ["Base.Glasses"] = "Eyes",
                    }
                    return {
                        getBodyLocation = function()
                            return locations[fullType]
                        end,
                    }
                end,
            },
        }

        T.load("ProjectHoomans", "shared",
            "PNC/Core/Identity/PNC_Identity_Appearance.lua")

        local Appearance = PNC.Identity.Appearance
        local normalized = Appearance.Normalize({
            outfit = { mode = "none" },
            slots = {
                Torso = {
                    mode = "item",
                    type = "Base.Shirt",
                    wornSlot = "Torso",
                    itemState = { visualTextureChoice = 3 },
                },
                Hat = { mode = "none" },
            },
        })
        T.equal(normalized.outfit.mode, "none", "none outfit is explicit")
        T.equal(normalized.slots.Torso.itemState.visualTextureChoice, 3,
            "appearance preserves item visual state")
        T.equal(Appearance.Normalize({
            outfit = { mode = "item", id = "Police" },
        }).outfit.id, "Police", "canonical outfit normalizes to a named preset")

        local resolved = Appearance.Resolve({ appearance = normalized }, {
            "Base.Shirt", "Base.Hat", "Base.Glasses",
        })
        T.equal(#resolved.itemSpecs, 1, "none removes inherited clothing")
        T.equal(resolved.itemSpecs[1].type, "Base.Shirt",
            "selected clothing survives resolution")
        T.equal(resolved.itemSpecs[1].itemState.visualTextureChoice, 3,
            "selected visual metadata reaches inventory template")

        local namedWithExactSlot = Appearance.Normalize({
            outfit = { mode = "item", id = "CostumeFrogman" },
            slots = {
                Torso = {
                    mode = "item",
                    type = "Base.Shirt",
                    wornSlot = "Torso",
                },
            },
        })
        T.truthy(Appearance.HasExplicitSlots(namedWithExactSlot),
            "exact clothing slots are authoritative")
        local namedResolved = Appearance.Resolve({ appearance = namedWithExactSlot }, {
            "Base.Hat",
        })
        T.equal(#namedResolved.itemSpecs, 1,
            "named outfit does not add archetype clothing to exact slots")
        T.equal(namedResolved.itemSpecs[1].type, "Base.Shirt",
            "exact clothing remains the only resolved slot item")

        PNC.Identity.Index = function() return 1 end
        PNC.Identity.NormalizeSeed = function(value) return tonumber(value) or 1 end
        PNC.Identity.ResolveArchetypeID = function(source)
            return source and source.archetypeID or "General"
        end
        PNC.Identity.ApplyRecordIdentity = function(record)
            record.identity = record.identity or { survivor = {} }
            record.identity.survivor = record.identity.survivor or {}
            record.identity.displayName = record.displayName
            record.identity.isFemale = record.isFemale == true
            record.identitySeed = tonumber(record.identitySeed) or 1
            record.archetypeID = record.archetypeID or "General"
            return record
        end
        PNC.Archetypes = {
            Get = function(id)
                return {
                    id = tostring(id or "General"),
                    label = "General",
                }
            end,
        }
        T.load("ProjectHoomans", "shared",
            "PNC/Core/Identity/PNC_Identity_Profile.lua")
        PNC.Identity.GetCoreArchetypePlan = function(record)
            return {
                archetypeID = record.archetypeID,
                appearance = namedWithExactSlot,
                appearanceItems = { "Base.Hat" },
                spawnOutfit = { male = "Police", female = "Police" },
            }
        end
        local rolledExact = PNC.Identity.RollAppearance({
            id = "npc_exact",
            displayName = "Exact Person",
            isFemale = false,
            archetypeID = "General",
            identitySeed = 1,
            identity = { survivor = {} },
            appearance = namedWithExactSlot,
        })
        T.equal(rolledExact.outfit, nil,
            "exact appearance suppresses named outfit at runtime")

        local cyclicRecord = {
            id = "npc_cyclic_runtime",
            displayName = "Cyclic Runtime",
            isFemale = false,
            archetypeID = "General",
            identitySeed = 2,
            identity = { survivor = {} },
            runtime = {
                localNavigation = { provider = "engine_path" },
            },
        }
        cyclicRecord.runtime.localNavigation.record = cyclicRecord
        local cyclicAppearance = PNC.Identity.RollAppearance(cyclicRecord)
        T.truthy(cyclicAppearance, "cyclic live record appearance resolved")
        T.equal(cyclicRecord.runtime.localNavigation.record, cyclicRecord,
            "appearance resolution preserved live navigation back-reference")

        local priorCache = cyclicRecord.runtime.appearanceCache
        local priorItems = priorCache.outfitItemSpecs
        local priorKey = cyclicRecord.runtime.appearanceCacheKey
        cyclicRecord.appearance = Appearance.Normalize(namedWithExactSlot)
        cyclicRecord.appearance.voice = { mode = "item", prefix = "VoiceMale", type = 1, pitch = 100 }
        cyclicRecord.identity.survivor.voicePrefix = "VoiceMale"
        cyclicRecord.identity.survivor.voiceType = 1
        cyclicRecord.identity.survivor.voicePitch = 100
        local voiceCache = PNC.Identity.RollAppearance(cyclicRecord)
        T.equal(voiceCache, priorCache, "voice edit retains the actual shared appearance cache")
        T.equal(voiceCache.outfitItemSpecs, priorItems, "voice edit retains exact clothing objects")
        T.equal(cyclicRecord.runtime.appearanceCacheKey, priorKey, "voice does not invalidate the visual cache key")
        T.equal(voiceCache.voicePitch, 100, "audio state still updates on the retained cache")

        local random = Appearance.Resolve({
            appearance = Appearance.Normalize({ outfit = { mode = "random" } }),
        }, {
            {
                type = "Base.Shirt",
                wornSlot = "Torso",
                itemState = { visualTextureChoice = 7 },
            },
        })
        T.equal(random.itemSpecs[1].itemState.visualTextureChoice, 7,
            "random policy can reuse captured runtime metadata")
        T.truthy(Appearance.Validate(normalized),
            "non-conflicting appearance validates")

        local legacyAliases = Appearance.Normalize({
            outfit = { mode = "none" },
            slots = {
                Torso = {
                    mode = "item",
                    type = "Base.ShirtNative",
                    wornSlot = "Torso_Upper",
                },
                Legs = {
                    mode = "item",
                    type = "Base.TrousersNative",
                    wornSlot = "Legs",
                },
            },
        })
        T.truthy(Appearance.Validate(legacyAliases),
            "legacy aliases validate through native item metadata")
        T.equal(#exclusivityCalls, 1,
            "legacy aliases did not perform one native exclusivity check")

        local unresolvedAlias = Appearance.Normalize({
            outfit = { mode = "none" },
            slots = {
                Unknown = {
                    mode = "item",
                    type = "Base.UnknownClothing",
                    wornSlot = "Torso_Upper",
                },
                Legs = {
                    mode = "item",
                    type = "Base.TrousersNative",
                    wornSlot = "Legs",
                },
            },
        })
        local callsBeforeUnresolved = #exclusivityCalls
        T.truthy(Appearance.Validate(unresolvedAlias),
            "unresolved aliases fail safely without native slot validation")
        T.equal(#exclusivityCalls, callsBeforeUnresolved,
            "unresolved alias crossed the native exclusivity boundary")
        T.equal(Appearance.Signature(normalized), Appearance.Signature(normalized),
            "appearance signature is stable")
    end)

    T.test("unique_npc_editor_model", function()
        -- uses shared kernel T
        local function deepCopy(value)
            if type(value) ~= "table" then return value end
            local output = {}
            for key, child in pairs(value) do output[deepCopy(key)] = deepCopy(child) end
            return output
        end

        PNC = {
            Core = { DeepCopy = deepCopy },
            Identity = {},
            Inventory = { Queries = {} },
            SkillCatalog = {
                Find = function(id)
                    return tostring(id) == "Cooking" and { id = "Cooking" } or nil
                end,
            },
            NPCTraits = {
                NormalizeID = function(id)
                    id = tostring(id or "")
                    return (id == "steady" or id == "reckless") and id or nil
                end,
                ResolveSet = function(source)
                    local conflicts = {}
                    if source.steady and source.reckless then
                        conflicts[1] = { preferred = "steady", discarded = "reckless" }
                    end
                    return source, conflicts
                end,
            },
            UniqueNPCs = {},
        }

        PNC.Inventory.Queries.ToDefinitionSpec = function(item, key, preferred)
            local output = deepCopy(item)
            output.id = nil
            output.container = nil
            output.bagContainer = nil
            output.templateKey = nil
            output.key = key
            output.preferredContainer = preferred
            return output
        end

        PNC.UniqueNPCs.NormalizeDefinition = function(definition)
            if not definition.id or not definition.displayName
                or type(definition.isFemale) ~= "boolean"
            then
                return nil, "invalid_definition"
            end
            return deepCopy(definition)
        end
        PNC.UniqueNPCs.Resolve = function(definition)
            return {
                id = nil,
                uniqueDefinitionId = definition.id,
                displayName = definition.displayName,
                name = definition.displayName,
                isFemale = definition.isFemale,
                identitySeed = definition.identitySeed or 42,
                identity = { survivor = {} },
                dynamicTraits = { generated = true },
                archetypeID = definition.archetypeID,
                equipmentSpawnMode = definition.equipmentSpawnMode,
            }
        end
        PNC.Inventory.EnsureRecordInventory = function(record)
            record.inventory = record.inventory or {
                revision = 0, items = {}, containers = { root = { items = {} } },
            }
            return record.inventory
        end
        PNC.Inventory.SyncEquipmentFromInventory = function() return {} end

        package.preload["PNC/Core/Identity/PNC_UniqueNPCs"] = function()
            return PNC.UniqueNPCs
        end
        package.preload["PNC/Core/Inventory/PNC_Inventory"] = function()
            return PNC.Inventory
        end

        T.load("ProjectHoomans", "shared",
            "PNC/Core/Identity/PNC_Identity_Appearance.lua")
        T.load("ProjectHoomans", "client", "PNC/Identity/PNC_UniqueNPCDraft.lua")
        T.equal(require "PNC/UI/UniqueNPCEditor/PNC_UniqueNPCEditorModel",
            PNC.UniqueNPCEditorModel, "stable editor entry must return canonical model")
        T.falsy(PNC.UniqueNPCEditorWindow, "authoring model loaded a window")

        local draft = PNC.UniqueNPCEditorModel.New()
        T.equal(draft.appearance.outfit.mode, "random",
            "new drafts default to a stable clothed look")
        local randomizedDraft = PNC.UniqueNPCEditorModel.New()
        PNC.UniqueNPCEditorModel.Randomize(randomizedDraft)
        T.equal(randomizedDraft.appearance.outfit.mode, "random",
            "randomize explicitly enables inherited clothing")
        local preview = PNC.UniqueNPCEditorModel.BuildPreviewDraft(draft)
        T.equal(preview.displayName, "Preview Survivor",
            "blank drafts receive a temporary preview name")
        T.equal(draft.displayName, "", "preview fallback does not mutate the draft")
        draft.displayName = "Gorgon Ramsee"
        draft.isFemale = true
        draft.archetypeID = "Chef"
        draft.factionID = "faction:editor"
        draft.skillLevels = { Cooking = 10 }
        draft.identity.survivor.forename = "Gorgon"
        draft.identity.survivor.surname = "Ramsee"
        draft.identity.survivor.hairModel = "Long"
        draft.runtimeRecord = {
            inventory = {
                items = {
                    generated = { id = "generated", type = "Base.Shirt", templateKey = "tmpl:look:shirt" },
                    money = { id = "money", type = "Base.Money", stack = 1000,
                        templateKey = "editor:editor-draft:1", itemState = {
                            visualTextureChoice = 2,
                            visualColorR = 0.25,
                            modData = { picture = "custom-picture", variant = 3 },
                        } },
                },
                containers = { root = { items = { "generated", "money" } } },
            },
        }

        local definition = PNC.UniqueNPCEditorModel.BuildDefinition(draft)
        T.equal(definition.id, "unique:gorgonramsee", "name-derived definition id")
        local first, last = PNC.UniqueNPCEditorModel.NameParts(draft)
        T.equal(first, "Gorgon", "first name remains a separate identity field")
        T.equal(last, "Ramsee", "surname remains a separate identity field")
        local valid = PNC.UniqueNPCEditorModel.Validate(draft)
        T.equal(valid, true, "separate first and surname fields validate")
        T.equal(definition.skillLevels.Cooking, 10, "authored skill preserved")
        T.equal(definition.identity.survivor.hairModel, "Long", "authored appearance preserved")
        T.equal(definition.factionID, "faction:editor",
            "registry keeps the existing Unique faction authoring field")
        T.equal(#definition.startingItems, 1, "generated inventory omitted")
        T.equal(definition.startingItems[1].stack, 1000, "custom money preserved")
        T.equal(definition.startingItems[1].itemState.visualTextureChoice, 2,
            "item visual metadata preserved")
        T.equal(definition.startingItems[1].itemState.modData.picture,
            "custom-picture", "item modData preserved")
        T.equal(definition.startingItems[1].key, "editor:unique:gorgonramsee:1",
            "editor item receives stable export key")
        T.equal(definition.identitySeed, nil, "runtime identity seed is not authored")
        T.equal(definition.hpMax, nil, "health is not editor-authored")
        T.equal(definition.outfit, nil, "outfit is not editor-authored")

        draft.appearance = {
            outfit = { mode = "item", id = "CostumeFrogman" },
            slots = {
                Torso = {
                    mode = "item",
                    type = "Base.Shirt",
                    wornSlot = "Torso",
                },
            },
        }
        draft.runtimeRecord.inventory.items.generated.wornSlot = "Torso"
        draft.runtimeRecord.inventory.items.generated.itemState = {
            visualTextureChoice = 6,
            visualColorR = 0.1,
            visualColorG = 0.2,
            visualColorB = 0.3,
        }
        local exactDefinition = PNC.UniqueNPCEditorModel.BuildDefinition(draft)
        T.equal(exactDefinition.appearance.slots.Torso.type, "Base.Shirt",
            "worn preview clothing is exported as an appearance slot")
        T.equal(exactDefinition.appearance.slots.Torso.itemState.visualTextureChoice, 6,
            "worn clothing visual metadata is exported")
        T.equal(#exactDefinition.startingItems, 1,
            "presentation clothing is not duplicated into starting inventory")
        local addedSkill, duplicateSkill = PNC.UniqueNPCEditorModel.TryAddSkill(
            draft, "Cooking", 9)
        T.equal(addedSkill, false, "duplicate skills are rejected")
        T.equal(duplicateSkill, "skill_duplicate", "duplicate skill reason")
        local addedTrait = PNC.UniqueNPCEditorModel.TryAddTrait(
            draft, "npc", "steady")
        T.equal(addedTrait, true, "first NPC trait is accepted")
        local conflictTrait, conflictReason = PNC.UniqueNPCEditorModel.TryAddTrait(
            draft, "npc", "reckless")
        T.equal(conflictTrait, false, "conflicting NPC traits are rejected")
        T.equal(conflictReason, "trait_conflict", "trait conflict reason")
        T.equal(PNC.UniqueNPCEditorModel.FileName(draft), "GorgonRamsee.txt",
            "human-readable produced filename")
        local previewDraft = PNC.UniqueNPCEditorModel.BuildPreviewDraft(draft)
        local previewRecord = PNC.UniqueNPCEditorModel.EnsureRuntimeRecord(
            previewDraft, true)
        local updatedPreview = PNC.UniqueNPCEditorModel.UpdatePreviewDraft(
            previewDraft, draft)
        T.equal(PNC.UniqueNPCEditorModel.EnsureRuntimeRecord(updatedPreview, false),
            previewRecord, "name edits retain the cached preview record")
        T.equal(previewRecord.dynamicTraits.generated, true,
            "generated fallback traits survive ordinary edits")

        PNC.Identity.BuildPortraitSummary = function(record)
            local appearance = record.runtime and record.runtime.appearanceCache or {}
            local equipment = record.equipment or {}
            local visuals = equipment.wornVisuals and equipment.wornVisuals.Shirt or {}
            return {
                revision = tostring(appearance.hairModel or "")
                    .. ":" .. tostring(visuals.textureChoice or ""),
            }
        end
        previewRecord.runtime = {
            appearanceCache = {
                hairModel = "Long",
                beardModel = "Chin",
                hairColor = { r = 0.3, g = 0.2, b = 0.1 },
                skinColor = { r = 0.8, g = 0.6, b = 0.5 },
                outfitItems = { "Base.Shirt", "Base.Trousers" },
            },
        }
        previewRecord.equipment = {
            worn = { Shirt = "Base.Shirt" },
            wornVisuals = { Shirt = { textureChoice = 3, modelIndex = 1 } },
        }
        draft.equipment = deepCopy(previewRecord.equipment)
        local firstPreviewSpec = PNC.UniqueNPCEditorModel.BuildPortraitSpec(
            updatedPreview)
        draft.identity.survivor.hairModel = "Short"
        draft.appearanceAuthored.hairModel = true
        draft.identity.survivor.hairStubble = true
        draft.appearanceAuthored.hairStubble = true
        updatedPreview = PNC.UniqueNPCEditorModel.UpdatePreviewDraft(
            updatedPreview, draft)
        local secondPreviewSpec = PNC.UniqueNPCEditorModel.BuildPortraitSpec(
            updatedPreview)
        T.equal(secondPreviewSpec.appearance.hairModel, "Short",
            "preview applies the newly selected hair")
        T.equal(secondPreviewSpec.appearance.hairColor.r, 0.3,
            "hair edit preserves generated hair color")
        T.equal(secondPreviewSpec.appearance.outfitItems[1], "Base.Shirt",
            "hair edit preserves generated outfit")
        T.equal(secondPreviewSpec.equipment.wornVisuals.Shirt.textureChoice, 3,
            "hair edit preserves clothing visual metadata")
        T.falsy(firstPreviewSpec.key == secondPreviewSpec.key,
            "visual edit advances the portrait revision")

        T.equal(secondPreviewSpec.appearance.hairStubble, true, "retained preview receives the stubble edit")
        draft.identity.survivor.hairStubble = false
        updatedPreview = PNC.UniqueNPCEditorModel.UpdatePreviewDraft(updatedPreview, draft)
        local shavedPreview = PNC.UniqueNPCEditorModel.BuildPortraitSpec(updatedPreview)
        T.equal(shavedPreview.appearance.hairStubble, false, "retained preview clears the stubble edit")
        T.falsy(secondPreviewSpec.key == shavedPreview.key, "turning off stubble refreshes the portrait descriptor")

        local loaded = PNC.UniqueNPCEditorModel.FromDefinition({
            id = "unique:loaded",
            displayName = "Loaded Person",
            isFemale = false,
            identity = { nickname = "Loady" },
            startingItems = { { type = "Base.Money", stack = 1000 } },
        })
        local loadedDefinition = PNC.UniqueNPCEditorModel.BuildDefinition(loaded)
        T.equal(loadedDefinition.startingItems[1].stack, 1000,
            "loaded authored inventory survives before preview")
        T.equal(loadedDefinition.identity.nickname, "Loady",
            "draft definition keeps canonical nickname")
        -- Definition persistence uses the same authoring API without a window.
        local files, entries = {}, {}
        local Database = { ROOT = "Hoomans", INDEX_PATH = "Hoomans/UniqueNPCIndex.txt" }
        function Database.GetDirectory() return "Hoomans/NPC Definitions" end
        function Database.SafeFileName(name)
            return type(name) == "string" and name:match("^[%w%._%-]+%.txt$") or nil
        end
        function Database.WriteFile(kind, name, content)
            T.equal(kind, "npc")
            files[name] = content
            return true
        end
        function Database.Upsert(kind, name, entry)
            T.equal(kind, "npc")
            entries[name] = entry
            return true
        end
        function Database.List()
            local result = {}
            for _, entry in pairs(entries) do result[#result + 1] = entry end
            return result
        end
        function Database.ReadFile(_, name) return files[name], "file_missing" end
        PNC.DefinitionDatabase = Database
        package.loaded["PNC/Core/Definitions/PNC_DefinitionDatabase"] = Database
        local Storage = require "PNC/Identity/PNC_UniqueNPCDefinitionStore"
        local ok, fileName, stored = Storage.Save(loaded, true)
        T.truthy(ok, fileName)
        T.equal(fileName, "LoadedPerson.txt")
        T.equal(stored.id, "unique:loaded")
        local Json = require "PsychopatzCore/Serialization/PsychopatzJson"
        local payload = Json.Decode(files[fileName])
        T.equal(payload.schemaVersion, 2)
        T.equal(payload.kind, "ProjectHoomans.UniqueNPC")
        T.truthy(payload.produced)
        T.falsy(payload.definition.identitySeed, "preview seed leaked into definition")
        T.equal(payload.definition.fields["identity.nickname"], "Loady",
            "storage uses canonical nickname field")
        local loadedAgain = Storage.LoadFile(fileName)
        T.equal(loadedAgain.id, stored.id)
        T.equal(loadedAgain.identity.nickname, "Loady",
            "canonical nickname survives save and load")
        T.equal(#Storage.List(), 1)
        local rejected, reason = Storage.LoadFile("../bad.txt")
        T.falsy(rejected)
        T.equal(reason, "invalid_file_name")
        T.falsy(PNC.UniqueNPCEditorWindow)
        local Model = PNC.UniqueNPCEditorModel
        local slotDraft = Model.New()
        slotDraft.displayName = "Robin Tester"
        slotDraft.identity.survivor = { forename = "Robin", surname = "Tester" }
        slotDraft.startingItems = { { key = "authoring:held:primary", type = "Base.Axe", equipSlot = "primary" } }
        slotDraft.authoredFields.startingItems = true
        local retained = { identitySeed = 999, identity = { survivor = {} },
            startingItems = { { key = "old", type = "Base.Money" } }, equipmentSpawnMode = "none",
            runtime = { appearanceCache = { hairModel = "Stable" } },
            inventory = { items = { old = { type = "Base.Money", templateKey = "editor:old" } } } }
        local slotPreview = Model.UpdatePreviewDraft({ runtimeRecord = retained }, slotDraft)
        local previewDefinition = Model.BuildDefinition(slotPreview)
        T.equal(previewDefinition.startingItems[1].type, "Base.Axe", "old retained inventory cannot overwrite the slot edit")
        local rebuilds = 0
        PNC.Inventory.CreateFromTemplate = function(record)
            rebuilds = rebuilds + 1
            record.inventory = { items = { edited = deepCopy(record.startingItems[1]) } }
        end
        Model.EnsureRuntimeRecord(slotPreview, false)
        T.equal(rebuilds, 1, "changed startingItems rebuild the retained preview inventory")
        T.equal(slotPreview.runtimeRecord.inventory.items.edited.type, "Base.Axe", "preview materializes the new held item")
        T.equal(slotPreview.runtimeRecord.identitySeed, 999, "inventory edit preserves runtime identity seed")
        Model.EnsureRuntimeRecord(slotPreview, false)
        T.equal(rebuilds, 1, "unchanged preview does not rebuild inventory again")
        T.truthy(Model.SyncFromRuntime(slotPreview), "legacy inventory changes can still synchronize back")
        slotDraft.startingItems = {
            { key = "water", type = "Base.WaterBottle", preferredContainer = "bag" },
            { key = "pack", type = "Base.Bag", maxWeight = 20, wornSlot = "Back" },
        }
        local colorDraft = Model.New()
        colorDraft.displayName = "Jamie Tester"
        local oldShirt = { mode = "item", type = "Base.Shirt", wornSlot = "Torso",
            itemState = { visualTintR = .2, visualTintG = .3, visualTintB = .4 } }
        local oldLook = { outfit = { mode = "none" }, slots = { Torso = oldShirt } }
        local oldColorPreview = { runtimeRecord = {
            identitySeed = 999, appearance = oldLook, equipmentSpawnMode = "none",
            inventory = { items = { shirt = deepCopy(oldShirt) } },
        } }
        colorDraft.appearance = deepCopy(oldLook)
        colorDraft.appearance.slots.Torso.itemState.visualTintR = .8
        local colorPreview = Model.UpdatePreviewDraft(oldColorPreview, colorDraft)
        T.equal(Model.BuildDefinition(colorPreview).appearance.slots.Torso.itemState.visualTintR,
            .8, "saved definition uses the authored tint over the retained shirt")
        PNC.Inventory.CreateFromTemplate = function(record)
            record.inventory = { items = { shirt = deepCopy(record.appearance.slots.Torso) } }
        end
        local appliedColor = Model.EnsureRuntimeRecord(colorPreview, false)
        T.equal(appliedColor.inventory.items.shirt.itemState.visualTintR, .8,
            "changing the same shirt's tint rebuilds the retained preview with the authored color")
        T.equal(appliedColor.identitySeed, 999, "variant edit keeps the identity seed")

        local packed = Model.BuildDefinition(slotDraft)
        T.equal(packed.startingItems[1].type, "Base.Bag", "bags materialize before their contents even when authored last")
        T.equal(packed.startingItems[2].preferredContainer, "bag", "bag destination remains canonical")

        local voiceDraft = Model.New()
        voiceDraft.displayName = "Voice Tester"
        voiceDraft.identity.survivor = { forename = "Voice", surname = "Tester", voicePrefix = "VoiceMale", voiceType = 0, voicePitch = 100 }
        voiceDraft.appearance.voice = { mode = "item", prefix = "VoiceMale", type = 0, pitch = 100 }
        T.truthy(Model.BuildDefinition(voiceDraft), "native positive pitch endpoint is valid")
        voiceDraft.identity.survivor.voicePitch = -100
        voiceDraft.appearance.voice.pitch = -100
        T.truthy(Model.BuildDefinition(voiceDraft), "native negative pitch endpoint is valid")
        voiceDraft.runtimeRecord = { startingItems = {}, equipmentSpawnMode = "none", identitySeed = 7,
            identity = { survivor = {} }, inventory = { items = {} }, runtime = { appearanceCache = { token = "stable" } },
            appearance = PNC.Identity.Appearance.Normalize(voiceDraft.appearance) }
        voiceDraft.identity.survivor.voicePitch = 101
        voiceDraft.appearance.voice.pitch = 101
        local retainedInventory = voiceDraft.runtimeRecord.inventory
        local invalidRecord, invalidReason = Model.EnsureRuntimeRecord(voiceDraft, false)
        T.falsy(invalidRecord, "invalid edit returns a validation result")
        T.equal(invalidReason, "number_above_max", "validation reason propagates")
        T.equal(voiceDraft.runtimeRecord.inventory, retainedInventory, "invalid edit leaves valid inventory untouched")
        voiceDraft.identity.survivor.voicePitch = 12
        voiceDraft.appearance.voice.pitch = 12
        local audioRebuilds = 0
        PNC.Inventory.CreateFromTemplate = function() audioRebuilds = audioRebuilds + 1 end
        local recovered = Model.EnsureRuntimeRecord(voiceDraft, false)
        T.truthy(recovered, "valid edit recovers after rejection")
        T.equal(audioRebuilds, 0, "voice-only edit never rebuilds inventory")
        T.equal(recovered.runtime.appearanceCache.token, "stable", "voice edit retains exact cached visual state")

        local beforeAudioSpec = Model.BuildPortraitSpec(voiceDraft)
        voiceDraft.identity.survivor.voicePitch = 45
        voiceDraft.appearance.voice.pitch = 45
        local afterAudioSpec = Model.BuildPortraitSpec(voiceDraft)
        T.equal(afterAudioSpec.key, beforeAudioSpec.key, "audio-only edit does not recreate the native portrait descriptor")
        T.falsy(afterAudioSpec.appearance.voicePitch, "render projection does not carry voice-only fields")
        local capture = require "PNC/Identity/PNC_UniqueNPCOutfitCapture"
        local captures = 0
        capture.Capture = function()
            captures = captures + 1
            return { Shirt = { mode = "item", type = "Base.Shirt", itemState = { visualTextureChoice = 6 } } }
        end
        local oldPreset = Model.New()
        oldPreset.displayName = "Old Preset"
        oldPreset.identity.survivor = { forename = "Old", surname = "Preset" }
        oldPreset.appearance = { outfit = { mode = "item", id = "Police" }, slots = {} }
        local namedPreview = Model.BuildPreviewDraft(oldPreset)
        oldPreset.identity.survivor.voicePitch = 50
        local updatedNamed = Model.UpdatePreviewDraft(namedPreview, oldPreset)
        T.equal(captures, 1, "older named outfit is materialized once for preview")
        T.equal(updatedNamed.appearance.slots.Shirt.itemState.visualTextureChoice, 6, "ordinary edit reuses named outfit visual choices")
        T.falsy(oldPreset.appearance.slots.Shirt, "preview materialization does not modify authored preset intent")
        local namedDefinition = Model.BuildDefinition(oldPreset)
        T.falsy(namedDefinition.appearance.slots.Shirt, "saving an unchanged old preset does not author generated clothing")
        -- A deliberate debug reroll replaces explicit visual choices instead of only
        -- changing a seed behind a fixed outfit/hair policy.
        local look = PNC.UniqueNPCEditorModel.New({ previewSeed = 12 })
        look.displayName = "Audit Example"
        look.identity.survivor = { forename = "Audit", surname = "Example", hairModel = "Long", skinTexture = "MaleBody05" }
        look.skillLevels = { Cooking = 8 }
        look.npcTraits = { steady = true }
        look.startingItems = { { type = "Base.Axe", equipSlot = "primary", key = "held" },
            { type = "Base.Money", stack = 2, key = "carried" }, { type = "Base.OldShirt", wornSlot = "Torso", key = "old" } }
        look.authoredFields.startingItems = true
        look.appearance = { outfit = { mode = "item", id = "Old" }, slots = { Torso = { mode = "item", type = "Base.OldShirt" } } }
        PNC.Identity.RollSeed = function() return 66 end
        getAllOutfits = function() return { size = function() return 2 end, get = function(_, n) return n == 0 and "LookA" or "LookB" end } end
        local captures = 0
        PNC.UniqueNPCOutfitCapture.Capture = function(id)
            captures = captures + 1
            return { Torso = { mode = "item", type = "Base.Shirt" .. id, wornSlot = "Torso", itemState = { visualTextureChoice = captures } } }
        end
        PNC.UniqueNPCEditorModel.Randomize(look)
        T.equal(look.previewSeed, 66, "debug look transaction advances the controlled generation")
        T.falsy(look.identity.survivor.hairModel, "debug reroll releases explicit hair")
        T.falsy(look.identity.survivor.skinTexture, "debug reroll releases explicit skin")
        T.equal(look.identity.survivor.forename, "Audit", "look reroll preserves biography")
        T.equal(look.skillLevels.Cooking, 8, "look reroll preserves attributes")
        T.equal(#look.startingItems, 2, "look reroll removes old clothing and preserves held/carried inventory")
        local rerolled = PNC.UniqueNPCEditorModel.BuildDefinition(look)
        T.equal(rerolled.appearance.slots.Torso.type, "Base.ShirtLookA", "new controlled clothing reaches canonical output")
        T.equal(rerolled.appearance.slots.Torso.itemState.visualTextureChoice, 1, "rerolled clothing carries exact native visual state")
        T.falsy(rerolled.identity.survivor.hairModel, "the saved result cannot recapture the old explicit hair")
        PNC.UniqueNPCEditorModel.Randomize(look)
        T.equal(look.previewSeed, 67, "repeated seed source cannot leave an explicit debug action stale")
        T.equal(look.appearance.slots.Torso.type, "Base.ShirtLookB", "the second controlled result replaces clothing")

        local genderPreview = PNC.UniqueNPCEditorModel.BuildPreviewDraft(look)
        genderPreview.isFemale = false
        local previousBody = PNC.UniqueNPCEditorModel.EnsureRuntimeRecord(genderPreview, true)
        genderPreview.isFemale = true
        local nextBody = PNC.UniqueNPCEditorModel.EnsureRuntimeRecord(genderPreview, false)
        T.truthy(previousBody ~= nextBody, "gender change creates a new body-specific runtime preview")
        T.equal(nextBody.isFemale, true, "new body uses selected gender")

        local skinDraft = Model.New()
        skinDraft.displayName = 'Skin Tester'; skinDraft.isFemale = false
        skinDraft.identity.survivor = { forename = 'Skin', surname = 'Tester', skinTexture = 'MaleBody05' }
        skinDraft.appearanceAuthored.skinTexture = true
        -- A real adapter rebind has no RGB authoring flag after clearing the field.
        skinDraft.appearanceAuthored.skinColor = nil
        skinDraft.runtimeRecord = { isFemale = false, identitySeed = 7, equipmentSpawnMode = 'none', startingItems = {},
            identity = { survivor = { skinTexture = 'MaleBody01', skinColor = { r = .1, g = .1, b = .1 } } },
            inventory = { items = {} }, appearance = PNC.Identity.Appearance.Normalize(skinDraft.appearance),
            runtime = { appearanceCache = { skinTexture = 'MaleBody01', skinColor = { r = .1, g = .1, b = .1 }, outfitItems = { 'Base.Shirt' } } } }
        local skinSpec = Model.BuildPortraitSpec(skinDraft)
        T.equal(skinSpec.appearance.skinTexture, 'MaleBody05', 'selected native skin tone reaches the portrait projection')
        T.falsy(skinSpec.appearance.skinColor, 'native tone selection clears stale custom RGB from the preview cache')
        T.equal(skinSpec.appearance.outfitItems[1], 'Base.Shirt', 'skin tone edits leave wardrobe state stable')
    end)

    T.test("unique_npc", function()
        -- uses shared kernel T
        local function deepCopy(value, seen)
            if type(value) ~= "table" then return value end
            seen = seen or {}
            if seen[value] then return seen[value] end
            local output = {}
            seen[value] = output
            for key, item in pairs(value) do
                output[deepCopy(key, seen)] = deepCopy(item, seen)
            end
            return output
        end

        local factoryCalls = 0
        local factoryDescription = {
            isFemale = function() return false end,
            setFemale = function(self, value) self.female = value end,
            getForename = function() return "FactoryFirst" end,
            getSurname = function() return "FactoryLast" end,
            getVoicePrefix = function() return "factory_voice" end,
            getVoiceType = function() return 2 end,
            getVoicePitch = function() return 4.5 end,
            getHumanVisual = function(self) return self.visual end,
            visual = {},
        }

        SurvivorType = { Neutral = 1 }
        SurvivorFactory = {
            CreateSurvivor = function()
                factoryCalls = factoryCalls + 1
                return factoryDescription
            end,
        }
        ZombRand = function(maximum) return math.max(0, math.floor(maximum) - 1) end

        PNC = {
            Core = { DeepCopy = deepCopy },
            Identity = {},
            Registry = { Loaded = true, Data = {} },
        }

        T.load("ProjectHoomans", "shared", "PNC/Core/Identity/PNC_Identity.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Identity/PNC_Identity_Names.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Identity/PNC_Identity_Factory.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Identity/PNC_Identity_ID.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Identity/PNC_UniqueNPCs.lua")

        local Unique = PNC.UniqueNPCs
        factoryDescription.visual.getSkinColor = function() return { r = .2, g = .1, b = .1 } end
        local chosenTone = PNC.Identity.GenerateResolvedIdentity({ isFemale = false, identity = { survivor = { skinTexture = "MaleBody02" } } })
        T.equal(chosenTone.survivor.skinColor, nil, "selected native texture cannot inherit random factory RGB")
        local inheritedTone = PNC.Identity.GenerateResolvedIdentity({ isFemale = false, identity = { survivor = { skinTexture = "MaleBody02", skinColor = { r = .4, g = .3, b = .2 } } } })
        T.equal(inheritedTone.survivor.skinColor.r, .4, "explicit inherited skin color is retained")
        factoryCalls = 0

        local ok, reason = Unique.RegisterInventoryTemplate({
            id = "unique:gorgon_ramsee:v1",
            version = 1,
            items = {
                { templateKey = "money", type = "Base.Money", stack = 1000 },
            },
        })
        T.truthy(ok, reason)

        local template = Unique.GetInventoryTemplate("unique:gorgon_ramsee:v1")
        T.equal(template.items[1].type, "Base.Money", "template item type")
        T.equal(template.items[1].stack, 1000, "template item stack")

        ok, reason = Unique.Register({
            id = "gorgon_ramsee",
            displayName = "Gorgon Ramsee",
            isFemale = true,
            identity = {
                nickname = "Gorgie",
                survivor = { surname = "Ramsee" },
            },
            hpMax = 175,
            combatProfile = { meleeDamage = 42 },
            equipment = { primaryFullType = "Base.KitchenKnife" },
            skillLevels = { Cooking = 10 },
            inventoryTemplateRef = "unique:gorgon_ramsee:v1",
        })
        T.truthy(ok, reason)

        local resolved = Unique.Resolve(Unique.Get("gorgon_ramsee"), {
            seed = 42,
            archetypeID = "Chef",
        })
        T.equal(factoryCalls, 1, "SurvivorFactory used for unique identity")
        T.equal(resolved.isFemale, true, "factory-compatible boolean gender")
        T.equal(resolved.identity.displayName, "Gorgon Ramsee", "display name")
        T.equal(resolved.identity.survivor.forename, "Gorgon",
            "display name supplies readable forename")
        T.equal(resolved.identity.survivor.surname, "Ramsee",
            "surname override")
        T.equal(resolved.identity.nickname, "Gorgie",
            "canonical nickname survives Unique resolution")
        T.equal(resolved.identity.survivor.voicePrefix, "factory_voice",
            "voice prefix comes from SurvivorFactory")
        T.equal(resolved.identity.survivor.voiceType, 2,
            "voice type comes from SurvivorFactory")
        T.equal(resolved.identity.survivor.voicePitch, 4.5,
            "voice pitch comes from SurvivorFactory")
        T.equal(resolved.skillLevels.Cooking, 10, "authored skill level")
        T.equal(resolved.hpMax, 175, "authored health")
        T.equal(resolved.combatProfile.meleeDamage, 42, "authored combat profile")
        T.equal(resolved.equipment.primaryFullType, "Base.KitchenKnife",
            "authored equipment")
        T.equal(resolved.inventoryTemplateRef, "unique:gorgon_ramsee:v1",
            "inventory reference")

        local runtimeID = PNC.Identity.GenerateNPCID(resolved.identity, "seed")
        T.truthy(string.match(runtimeID, "^npcGorgonRamsee_[0-9A-Z]+$"),
            "readable runtime NPC ID")

        SurvivorFactory.CreateSurvivor = function() return nil end
        local fallback = PNC.Identity.GenerateResolvedIdentity({
            id = "factory_fallback",
            isFemale = false,
            identitySeed = 11,
        })
        T.equal(fallback.displayName,
            PNC.IdentityNames.Generate(11, false, nil, {
                namespace = "projecthoomans.identity.npc_name",
            }),
            "deterministic name fallback")

        PNC.HoomansWorldView = {
            Registry = { uniqueNPCsByID = {} },
            EnsureLoaded = function() return true end,
            WorldAgeHours = function() return 12 end,
            Touch = function(_, reasonValue)
                PNC.HoomansWorldView.lastTouch = reasonValue
            end,
        }
        PNC.DirectorConfig = {
            UNIQUE_NPC_POOL_CHANCE = 1,
        }
        PNC.Core.IsAuthority = function() return true end
        T.load("ProjectHoomans", "server", "PNC/Director/PNC_UniqueNPCRegistry.lua")
        PNC.Registry.Get = function(npcID)
            return PNC.Registry.Data[npcID]
        end

        local claim, claimReason = PNC.UniqueNPCRegistry.ReserveForGeneration({
            generationId = "generation_unique_test",
            seed = 42,
            force = true,
        })
        T.truthy(claim, claimReason)
        T.equal(claim.definitionId, "gorgon_ramsee", "reserved definition")

        local committed, commitReason = PNC.UniqueNPCRegistry.CommitSpawn(
            claim,
            { id = runtimeID },
            12
        )
        T.truthy(committed, commitReason)
        T.equal(PNC.UniqueNPCRegistry.Get("gorgon_ramsee").status,
            "alive", "unique becomes alive")

        local duplicateClaim = PNC.UniqueNPCRegistry.ReserveForGeneration({
            generationId = "generation_unique_duplicate",
            seed = 43,
            force = true,
        })
        T.falsy(duplicateClaim, "alive unique cannot be reserved twice")

        local dead, deadReason = PNC.UniqueNPCRegistry.MarkDead({
            id = runtimeID,
            uniqueDefinitionId = "gorgon_ramsee",
            identitySeed = claim.identitySeed,
        }, "test_death", 13)
        T.truthy(dead, deadReason)
        T.equal(PNC.UniqueNPCRegistry.Get("gorgon_ramsee").status,
            "dead", "unique becomes permanently dead")

        PNC.Registry.Data[runtimeID] = {
            id = runtimeID,
            name = "Gorgon Ramsee",
            uniqueDefinitionId = "gorgon_ramsee",
            alive = false,
            presenceState = "corpse",
            tacticalClass = "neutral",
            x = 10,
            y = 20,
            z = 0,
            health = { current = 0, max = 175, state = "dead" },
            skillBaseLevels = { Cooking = 10 },
            affiliation = {
                factionID = "faction:kitchen",
                membershipStatus = "member",
                role = "chef",
                rank = "lead",
                communityID = "community:kitchen",
                communityRole = "cook",
            },
        }
        PNC.Factions = {
            GetPresentation = function() return {
                name = "Kitchen Faction", status = "active",
            } end,
        }
        PNC.Communities = {
            Get = function() return {
                name = "Kitchen Community", status = "stable",
            } end,
        }

        ok, reason = Unique.Register({
            id = "reconcile_me",
            displayName = "Reconcile Me",
            isFemale = false,
        })
        T.truthy(ok, reason)
        local interruptedClaim = PNC.UniqueNPCRegistry.ReserveForGeneration({
            generationId = "generation_unique_interrupted",
            seed = 44,
            force = true,
        })
        T.truthy(interruptedClaim, "interrupted reservation created")
        T.truthy(PNC.UniqueNPCRegistry.Reconcile(), "reconcile completed")
        T.falsy(PNC.UniqueNPCRegistry.Get("reconcile_me"),
            "orphaned reservation is released")

        local debugSnapshot, debugReason = PNC.UniqueNPCRegistry.BuildDebugSnapshot()
        T.truthy(debugSnapshot, debugReason)
        T.equal(debugSnapshot.counts.total, 2, "unique debug count")
        T.equal(debugSnapshot.counts.dead, 1, "dead unique debug count")
        local gorgonDebug
        for _, entry in ipairs(debugSnapshot.entries) do
            if entry.definitionId == "gorgon_ramsee" then gorgonDebug = entry end
        end
        T.truthy(gorgonDebug, "unique debug entry")
        T.equal(gorgonDebug.status, "dead", "debug lifecycle status")
        T.equal(gorgonDebug.runtime.affiliation.name, "Kitchen Faction",
            "debug faction presentation")
        T.equal(gorgonDebug.runtime.community.name, "Kitchen Community",
            "debug community presentation")
        T.equal(gorgonDebug.runtime.healthState, "dead", "debug health state")
    end)

    T.test("unique_npc_test_spawn", function()
        -- uses shared kernel T
        local captured

        PNC = {
            Core = {
                IsAuthority = function() return true end,
                GenerateID = function(prefix) return tostring(prefix) .. "_1" end,
            },
            Identity = {
                RollSeed = function() return 123 end,
            },
            Const = {
                ORDER_ROAM = "roam",
                ROAM_MODE_AREA = "area",
                ROAM_DEFAULT_RADIUS = 20,
            },
            UniqueNPCs = {
                Get = function(id)
                    return {
                        id = id,
                        displayName = "Gorgon Ramsee",
                        isFemale = false,
                        archetypeID = "Chef",
                    }
                end,
                Resolve = function(definition)
                    return {
                        id = nil,
                        uniqueDefinitionId = definition.id,
                        uniqueDefinitionVersion = 1,
                        displayName = definition.displayName,
                        name = definition.displayName,
                        isFemale = definition.isFemale,
                        identitySeed = 123,
                        appearance = { outfit = { mode = "none" }, slots = {} },
                        startingItems = {
                            {
                                type = "Base.Money",
                                stack = 1000,
                                itemState = { modData = { test = true } },
                            },
                        },
                    }
                end,
            },
            API = {
                Spawn = function(definition)
                    captured = definition
                    return { id = definition.id, name = definition.name }
                end,
            },
        }

        T.load("ProjectHoomans", "shared", "PNC/Core/API/PNC_API/UniqueNPCs.lua")

        local record, reason = PNC.API.UniqueNPCs.SpawnTest(
            "unique:gorgonramsee",
            {
                getX = function() return 100 end,
                getY = function() return 200 end,
                getZ = function() return 0 end,
            }
        )

        T.truthy(record, "test spawn returns a runtime record")
        T.equal(reason, "spawned", "test spawn reports success")
        T.equal(captured.id, "unique_test_1", "test spawn gets a temporary id")
        T.equal(captured.uniqueDefinitionId, nil,
            "test spawn does not carry the unique lifecycle id")
        T.equal(captured.uniqueDefinitionVersion, nil,
            "test spawn does not carry the unique lifecycle version")
        T.equal(captured.persist, false, "test spawn is not persistent")
        T.equal(captured.debug, true, "test spawn is marked debug")
        T.equal(captured.forceLive, true, "test spawn is immediately live")
        T.equal(captured.x, 101.5, "test spawn is offset from the player")
        T.equal(captured.startingItems[1].itemState.modData.test, true,
            "test spawn preserves authored item metadata")
    end)

    T.test("vanilla_live_events_perception", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "server" },
            { "PsychopatzCore", "common" },
        })
        package.path = "../psychopatzCore/Contents/mods/PsychopatzCore/" .. T.runtime("ProjectHoomans") .. "/media/lua/shared/?.lua;" .. package.path

        local mockHours = 72
        local spatialQueries = 0
        local deliveredBeats = {}
        local hooks = {
            OnAmbientSound = {},
            OnWorldSound = {},
            OnWeatherPeriodStart = {},
            OnThunderEvent = {},
        }

        isClient = function() return false end
        isServer = function() return true end
        getTimestampMs = function() return mockHours * 3600000 end
        getGameTime = function()
            return {
                getWorldAgeDaysSinceBegin = function() return mockHours / 24 end,
                getWorldAgeHours = function() return mockHours end,
            }
        end
        getCell = function()
            return {
                getGridSquare = function(_, x)
                    if x >= 8200 then
                        return { getRoom = function() return { name = "kitchen" } end }
                    end
                    return { getRoom = function() return nil end }
                end,
            }
        end
        instanceof = function(obj, cls)
            return type(obj) == "table" and obj._class == cls
        end

        Events = {}
        for k, v in pairs(hooks) do
            Events[k] = {
                Add = function(fn) v[#v + 1] = fn end,
            }
        end

        PsychopatzCore = {}
        local Core = require "PsychopatzCore/00_PsychopatzCore_Init"
        local ScopedWorldEvents = Core.ScopedWorldEvents
        local Observer = Core.VanillaEventObserver
        local CoreWKG = require "PsychopatzCore/WorldKnowledge/PsychopatzWorldKnowledge"

        local nearOut = { id = "npc_near_out", coreActorID = "actor_near_out", name = "Iris", alive = true, x = 8150, y = 11520, z = 0 }
        local nearIn = { id = "npc_near_in", coreActorID = "actor_near_in", name = "Cole", alive = true, x = 8210, y = 11520, z = 0 }
        local farActor = { id = "npc_far", coreActorID = "actor_far", name = "Dante", alive = true, x = 14000, y = 14000, z = 0 }

        PNC = {
            Core = {
                IsAuthority = function() return true end,
                Now = function() return mockHours * 3600000 end,
            },
            Registry = {
                Get = function(id)
                    for _, r in ipairs({ nearOut, nearIn, farActor }) do
                        if r.id == id then return r end
                    end
                    return nil
                end,
            },
            SpatialIndex = {
                QueryNPCs = function()
                    spatialQueries = spatialQueries + 1
                    return { nearOut, nearIn }
                end,
            },
            Semantics = {
                DialogueBeats = {
                    RegisterHook = function() end,
                    BuildWorldThread = function(a, b, spec) return { anchor = a, partner = b, spec = spec } end,
                    FindCalmSpeakerNearPoint = function() return nearOut, nearIn end,
                    Emit = function(name, payload)
                        deliveredBeats[#deliveredBeats + 1] = { name = name, payload = payload }
                        return true
                    end,
                },
            },
        }

        require "PNC/WorldKnowledge/PNC_WorldKnowledge"
        require "PNC/WorldKnowledge/PNC_WorldKnowledge_PZ"
        require "PNC/Semantics/Beats/PNC_SemanticBeats_HouseAlarm"

        ScopedWorldEvents.Reset()
        Observer.Reset()
        CoreWKG.Reset()
        PNC.WorldKnowledge.InstallCoreEventPerceptionHook()
        PNC.Semantics.DialogueBeats.ResetHouseAlarmRuntime()

        -- 1. Gunfire via Core OnAmbientSound -> single canonical fact shared by near NPCs with outdoor/indoor provenance
        for _, fn in ipairs(hooks.OnAmbientSound) do
            fn("MetaAssaultRifle1", 8155, 11525)
        end
        T.equal(spatialQueries, 1, "gunfire used 1 bounded spatial query")
        local qGunOut = PNC.WorldKnowledge.QueryActorFact(nearOut, { topic = "ambient.gunfire" }, mockHours)
        local qGunIn = PNC.WorldKnowledge.QueryActorFact(nearIn, { topic = "ambient.gunfire" }, mockHours)
        local qGunFar = PNC.WorldKnowledge.QueryActorFact(farActor, { topic = "ambient.gunfire" }, mockHours)
        T.equal(qGunOut.provenance, "witnessed", "outdoor actor witnesses gunfire")
        T.equal(qGunIn.provenance, "environmental", "indoor actor hears gunfire")
        T.equal(qGunFar.epistemicStatus, "unknown", "far actor stays ignorant")
        T.truthy(qGunOut.summary:find("rifle gunfire", 1, true) ~= nil, "gunfire realization uses weapon class")

        -- 2. Scream via OnAmbientSound
        mockHours = 73
        for _, fn in ipairs(hooks.OnAmbientSound) do
            fn("MetaScream", 8160, 11530)
        end
        local qScream = PNC.WorldKnowledge.QueryActorFact(nearIn, { topic = "ambient.scream" }, mockHours)
        T.equal(qScream.epistemicStatus, "known", "nearby actor hears scream")
        T.truthy(qScream.summary:find("screaming", 1, true) ~= nil, "scream renders cleanly")

        -- 3. House alarm (SP Alarm world sound -> Core fact + Beat emission, deduped!)
        mockHours = 74
        for _, fn in ipairs(hooks.OnWorldSound) do
            fn(8150, 11520, 0, 600, 600, { _class = "Alarm" })
        end
        local qAlarm = PNC.WorldKnowledge.QueryActorFact(nearIn, { topic = "world.house_alarm" }, mockHours)
        T.equal(qAlarm.epistemicStatus, "known", "nearby actor perceives house alarm")
        T.truthy(qAlarm.summary:find("alarm", 1, true) ~= nil, "house alarm renders cleanly")
        T.equal(#deliveredBeats, 1, "alarm beat delivered once")

        -- 4. Wildlife and thunder stay ephemeral (0 WorldKnowledge facts, 0 spatial queries)
        local queriesBeforeEphem = spatialQueries
        for i = 1, 50 do
            for _, fn in ipairs(hooks.OnAmbientSound) do
                fn("MetaDogBark", 8150, 11520)
                fn("MetaOwl", 8150, 11520)
                fn("MetaWolfHowl", 8150, 11520)
            end
            for _, fn in ipairs(hooks.OnThunderEvent) do
                fn(8150, 11520, true, true, true)
            end
        end
        T.equal(spatialQueries, queriesBeforeEphem, "ephemeral wildlife/thunder caused zero spatial NPC queries")
        T.equal(PNC.WorldKnowledge.QueryActorFact(nearOut, { topic = "ambient.dog_bark" }, mockHours).epistemicStatus,
            "unknown", "dog bark not persisted in WorldKnowledge")
        T.equal(PNC.WorldKnowledge.QueryActorFact(nearOut, { topic = "weather.thunder" }, mockHours).epistemicStatus,
            "unknown", "thunder not persisted in WorldKnowledge")

        -- 5. Told sharing of gunfire rumor keeps uncertain epistemic status
        local shared = assert(PNC.WorldKnowledge.PropagateConversation(nearOut, farActor, {
            authorized = true, channel = "conversation", max = 4, now = mockHours,
        }))
        T.truthy(#shared >= 1, "near actor can gossip gunfire/scream/alarm to far actor")
        local qGunTold = PNC.WorldKnowledge.QueryActorFact(farActor, { factID = qGunOut.fact.factID }, mockHours)
        T.equal(qGunTold.provenance, "told", "far actor receives gunfire via told")
        T.equal(qGunTold.epistemicStatus, "uncertain", "secondhand gunfire is uncertain rumor")
    end)

    T.test("vanilla_passage_door", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "shared" } })

        local ROOT = T.path("ProjectHoomans", "shared", "PNC/Core/Pathing/")

        -- The engine reports the door the managed body is pressed against through the
        -- feeler tile. The safety guard used to cancel vanilla movement and then rely
        -- on directional passage probing to open the same door; when the probe missed
        -- the geometry the body re-requested the blocked path forever (NPCs stalling at
        -- closed doors). These cases pin the guard-level behaviour: a closed door the
        -- body can open is opened and movement continues, a door it cannot open still
        -- cancels movement, and an open door is not treated as a blockage.
        local opened = false
        local synced = 0
        local doorLocked = false
        local doorBarricaded = false

        local doorSquare = {
            getX = function() return 10 end,
            getY = function() return 20 end,
            getZ = function() return 0 end,
            InvalidateSpecialObjectPaths = function() end,
            RecalcProperties = function() end,
        }

        local door = {
            __class = "IsoDoor",
            IsOpen = function() return opened end,
            isOpen = function() return opened end,
            isObstructed = function() return false end,
            isLocked = function() return doorLocked end,
            isLockedByKey = function() return doorLocked end,
            isBarricaded = function() return doorBarricaded end,
            -- Engine predicate (IsoDoor.couldBeOpen): the Lua layer must defer to it
            -- instead of re-deriving lock/barricade rules.
            couldBeOpen = function() return not (doorLocked or doorBarricaded) end,
            -- Engine character toggle (IsoDoor.ToggleDoor).
            ToggleDoor = function()
                if doorLocked or doorBarricaded then return end
                opened = not opened
            end,
            getSquare = function() return doorSquare end,
            DirtySlice = function() end,
            ToggleDoorSilent = function() opened = not opened end,
            syncIsoObject = function() synced = synced + 1 end,
            getProperties = function()
                return {
                    has = function() return false end,
                    get = function() return nil end,
                }
            end,
        }

        instanceof = function(object, className)
            return object ~= nil and object.__class == className
        end

        local warnings = {}
        PNC = {
            Core = {
                Now = function() return 5000 end,
                LogWarn = function(message) warnings[#warnings + 1] = message end,
            },
            PathService = {
                Internal = {
                    Core = {
                        Now = function() return 5000 end,
                        Distance = function(x1, y1, x2, y2)
                            local dx = x2 - x1
                            local dy = y2 - y1
                            return math.sqrt(dx * dx + dy * dy)
                        end,
                    },
                    SPECIAL_ACTION_COOLDOWN_MS = 500,
                    roundHalf = function(value)
                        if value > 0.25 then return 1 end
                        if value < -0.25 then return -1 end
                        return 0
                    end,
                    describeSquare = function(square)
                        return tostring(square:getX()) .. "," .. tostring(square:getY())
                    end,
                    describePoint = function(x, y, z)
                        return tostring(x) .. "," .. tostring(y) .. "," .. tostring(z)
                    end,
                    logMoveDebug = function() end,
                    logMoveWarning = function() end,
                },
            },
        }

        T.load(ROOT .. "PNC_PathService/PNC_PathService_Interactions.lua")
        T.load(ROOT .. "PNC_LiveBodyControl/PNC_LiveBodyControl_State.lua")

        local LiveBodyControl = PNC.LiveBodyControl
        local body = {
            getActionStateName = function() return "WalkToward" end,
            getX = function() return 10.5 end,
            getY = function() return 19.5 end,
            getZ = function() return 0 end,
            setPath2 = function() end,
            getForwardDirection = function()
                return { getX = function() return 0 end, getY = function() return 1 end }
            end,
            playSound = function() end,
        }
        LiveBodyControl.GetVanillaPassageAhead = function() return door, "door" end

        local blocked, kind = LiveBodyControl.BlockVanillaPassage(body, nil, 5000)
        T.equal(opened, true, "closed door ahead is opened by the guard")
        T.equal(blocked, false, "guard keeps vanilla movement once the door is open")
        T.equal(kind, "door", "guard reports the blocked passage kind")
        T.equal(synced > 0, true, "opened door is synchronized to other players")

        opened = true
        local warningCount = #warnings
        blocked = LiveBodyControl.BlockVanillaPassage(body, nil, 6000)
        T.equal(blocked, false, "open door is not treated as a blockage")
        T.equal(#warnings, warningCount, "open door does not raise a guard warning")

        opened = false
        doorLocked = true
        blocked, kind = LiveBodyControl.BlockVanillaPassage(body, nil, 20000)
        T.equal(opened, false, "locked door is not opened for an NPC from outside")
        T.equal(blocked, true, "locked door still cancels vanilla movement")
        T.equal(kind, "door", "locked door keeps the door kind")
        local guardWarning
        for index = 1, #warnings do
            if string.find(warnings[index], "vanilla_passage_guard", 1, true) then
                guardWarning = warnings[index]
            end
        end
        T.equal(guardWarning ~= nil, true, "locked door reports the guard decision")
        T.equal(string.find(guardWarning, "kind=door", 1, true) ~= nil, true,
            "guard warning names the door kind")

        -- The engine allows a locked door to be opened by the character on its inside
        -- side, which permanently clears the lock: an NPC inside a house must not need
        -- the player to open the door first.
        doorLocked = false
        opened = false
        PNC.PathService.Internal.Core.Now = function() return 30000 end
        blocked = LiveBodyControl.BlockVanillaPassage(body, nil, 30000)
        T.equal(opened, true, "NPC inside opens an unlocked door without the player")
        T.equal(blocked, false, "door opened from inside keeps vanilla movement")

        -- A barricaded door must stay shut as well.
        doorBarricaded = true
        opened = false
        blocked = LiveBodyControl.BlockVanillaPassage(body, nil, 40000)
        T.equal(opened, false, "barricaded door is not opened for an NPC")
        T.equal(blocked, true, "barricaded door still cancels vanilla movement")

        doorBarricaded = false

        -- Fence hazards can reach IsoZombie.tryThump after the PNC update callback.
        -- The guard must reset the exposed Java movement state before that engine
        -- phase, otherwise Build 42 enters the player-only climb state.
        local nativeResetCount = 0
        LiveBodyControl.ResetNativeMovementState = function()
            nativeResetCount = nativeResetCount + 1
            return true
        end
        LiveBodyControl.IsNativeMoving = function() return true end
        LiveBodyControl.GetVanillaPassageAhead = function()
            return {}, "fence"
        end
        local forcedIdleCount = 0
        local forcedIdleState = {}
        ZombieIdleState = {
            instance = function() return forcedIdleState end,
        }
        local idleFenceBody = {
            actionState = "idle",
            getActionStateName = function(self) return self.actionState end,
            getModData = function() return {} end,
            getNextX = function() return 11.0 end,
            getNextY = function() return 19.5 end,
            getX = function() return 10.5 end,
            getY = function() return 19.5 end,
            getZ = function() return 0 end,
            setPath2 = function() end,
            changeState = function(self, state)
                forcedIdleCount = forcedIdleCount + 1
                self.actionState = "idle"
            end,
        }
        local fenceBlocked, fenceKind = LiveBodyControl.BlockVanillaPassage(
            idleFenceBody, nil, 50000)
        T.equal(fenceBlocked, true, "fence hazard is blocked")
        T.equal(fenceKind, "fence", "fence hazard kind is reported")
        T.equal(nativeResetCount, 1,
            "fence guard resets the legacy native movement state")
        T.equal(forcedIdleCount, 1,
            "idle action context still resets the native root before tryThump")

        -- An actively owned PNC traversal must keep its animation owner and must not
        -- be reset by the generic vanilla-passage guard.
        idleFenceBody.getModData = function()
            return {
                PNC_BumpActionLease = true,
                PNC_BumpRequestedType = "ClimbFenceEnd",
            }
        end
        local ownedFenceBlocked = LiveBodyControl.BlockVanillaPassage(
            idleFenceBody, nil, 51000)
        T.equal(ownedFenceBlocked, false,
            "owned PNC fence traversal bypasses the vanilla guard")
        T.equal(forcedIdleCount, 1,
            "owned PNC fence traversal is not forced idle")

        -- An active PNC pathing traversal/fence lane must also bypass the vanilla
        -- guard even before the bump lease has latched on the body.
        idleFenceBody.getModData = function() return {} end
        local laneFenceBlocked = LiveBodyControl.BlockVanillaPassage(
            idleFenceBody, { traversalAction = { kind = "fence" } }, 52000)
        T.equal(laneFenceBlocked, false,
            "active pathing traversalAction bypasses vanilla fence guard")
        local laneVanillaFenceBlocked = LiveBodyControl.BlockVanillaPassage(
            idleFenceBody, { vanillaFenceAction = { kind = "fence" } }, 53000)
        T.equal(laneVanillaFenceBlocked, false,
            "active pathing vanillaFenceAction bypasses vanilla fence guard")
        T.equal(forcedIdleCount, 1,
            "active traversal lane is never forced idle by vanilla fence guard")
    end)

    T.test("vanilla_story_discovery", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "server" },
            { "PsychopatzCore", "common" },
        })
        package.path = "../psychopatzCore/Contents/mods/PsychopatzCore/" .. T.runtime("ProjectHoomans") .. "/media/lua/shared/?.lua;" .. package.path

        local mockHours = 120
        local hooks = {
            LoadChunk = {},
            OnSpawnVehicleEnd = {},
            OnSeeNewRoom = {},
        }

        isClient = function() return false end
        isServer = function() return true end
        getGameTime = function()
            return {
                getWorldAgeDaysSinceBegin = function() return mockHours / 24 end,
                getWorldAgeHours = function() return mockHours end,
            }
        end
        Events = {}
        for k, v in pairs(hooks) do
            Events[k] = {
                Add = function(fn) v[#v + 1] = fn end,
            }
        end

        PsychopatzCore = {}
        local Core = require "PsychopatzCore/00_PsychopatzCore_Init"
        local ScopedWorldEvents = Core.ScopedWorldEvents
        local Observer = Core.VanillaEventObserver
        local Discovery = Core.VanillaDiscoveryAdapter
        local Location = Core.WorldEventLocation
        local CoreWKG = require "PsychopatzCore/WorldKnowledge/PsychopatzWorldKnowledge"

        local scout = { id = "npc_scout", coreActorID = "actor_scout", name = "Eli", alive = true, x = 8155, y = 11525, z = 0 }
        local bystander = { id = "npc_bystander", coreActorID = "actor_bystander", name = "Tessa", alive = true, x = 14000, y = 4000, z = 0 }

        PNC = {
            Registry = {
                Get = function(id)
                    if id == scout.id then return scout end
                    if id == bystander.id then return bystander end
                    return nil
                end,
            },
            SpatialIndex = {
                QueryNPCs = function(x, y)
                    if math.abs(x - scout.x) < 150 and math.abs(y - scout.y) < 150 then
                        return { scout }
                    end
                    return {}
                end,
            },
        }

        require "PNC/WorldKnowledge/PNC_WorldKnowledge"
        require "PNC/WorldKnowledge/PNC_WorldKnowledge_PZ"

        ScopedWorldEvents.Reset()
        Observer.Reset()
        Discovery.Reset()
        CoreWKG.Reset()
        Location.ClearProviders()
        Location.RegisterProvider("rosewood_town", function(x, y)
            if x >= 8000 and x <= 8300 and y >= 11400 and y <= 11700 then
                return { settlementID = "settlement:rosewood", regionID = "region_south", label = "Rosewood Outskirts", kind = "settlement" }
            end
            return nil
        end, 10)
        PNC.WorldKnowledge.InstallCoreEventPerceptionHook()

        -- 1. Chunk stream captures Ambulance Crash without fabricating omniscient knowledge
        for _, fn in ipairs(hooks.LoadChunk) do
            fn({
                vehicleStorySpawnData = {
                    story = { getName = function() return "Ambulance Crash" end },
                    spawnX = 8150,
                    spawnY = 11520,
                },
                zones = {
                    {
                        type = "ZoneStory",
                        pickedRzStory = { getName = function() return "Murder Scene" end },
                        pickedXForZoneStory = 8165,
                        pickedYForZoneStory = 11535,
                    },
                },
            })
        end

        local beforeScout = PNC.WorldKnowledge.QueryActorFact(scout, { topic = "ambulance crash" }, mockHours)
        T.equal(beforeScout.epistemicStatus, "unknown", "no omniscience prior to actual discovery")

        -- 2. Scout explores area -> discovers Ambulance Crash & Murder Scene firsthand with location grounding
        local promoted = PNC.WorldKnowledge.DiscoverNearbyStories(scout, 80, mockHours)
        T.equal(#promoted, 2, "scout discovers 2 nearby stories")

        local ambScout = PNC.WorldKnowledge.QueryActorFact(scout, { topic = "ambulance crash" }, mockHours)
        T.equal(ambScout.epistemicStatus, "known", "scout knows ambulance crash")
        T.equal(ambScout.provenance, "witnessed", "ambulance discovery is witnessed")
        T.truthy(ambScout.summary:find("ambulance crash near Rosewood Outskirts", 1, true) ~= nil,
            "ambulance discovery renders location-grounded: " .. tostring(ambScout.summary))

        -- Bystander across map still knows nothing
        local ambBystanderBefore = PNC.WorldKnowledge.QueryActorFact(bystander, { topic = "ambulance crash" }, mockHours)
        T.equal(ambBystanderBefore.epistemicStatus, "unknown", "remote bystander stays ignorant")

        -- 3. Propagate discovery rumor to bystander -> uncertain secondhand discovery summary
        local shared = assert(PNC.WorldKnowledge.PropagateConversation(scout, bystander, {
            authorized = true,
            channel = "conversation",
            max = 4,
            now = mockHours + 1,
        }))
        T.equal(#shared, 2, "scout shares discovered stories")
        local ambBystanderAfter = PNC.WorldKnowledge.QueryActorFact(bystander, { factID = ambScout.fact.factID }, mockHours + 1)
        T.equal(ambBystanderAfter.provenance, "told", "bystander provenance is told")
        T.equal(ambBystanderAfter.epistemicStatus, "uncertain", "told discovery stays uncertain")
        T.truthy(ambBystanderAfter.summary:find("told me they found a ambulance crash near Rosewood Outskirts", 1, true) ~= nil,
            "told discovery summary: " .. tostring(ambBystanderAfter.summary))

        -- 4. Gunstore siege discovered on OnSeeNewRoom -> nearby scout acquires witnessed fact
        assert(Discovery.InspectRoomObservation({
            roomName = "gunstore",
            barricadeCount = 3,
            weaponBagCount = 2,
            deadBodyCount = 2,
            x = 8140,
            y = 11510,
        }, { nowHours = mockHours + 2 }))
        local gunScout = PNC.WorldKnowledge.QueryActorFact(scout, { topic = "sieged gunstore" }, mockHours + 2)
        T.equal(gunScout.epistemicStatus, "known", "scout witnesses sieged gunstore")
        T.equal(gunScout.provenance, "witnessed", "indoor room discovery marked witnessed")
    end)

    T.test("water_container", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local function copy(value)
            if type(value) ~= "table" then return value end
            local output = {}
            for key, entry in pairs(value) do output[key] = copy(entry) end
            return output
        end

        PNC = {
            Const = {
                GENERATOR_VERSION = 3,
                INVENTORY_OPLOG_MAX = 32,
                INVENTORY_ITEM_STATE_MAX_STRING_LENGTH = 1024,
                INVENTORY_ITEM_STATE_MAX_MODDATA_KEYS = 64,
            },
            Core = { DeepCopy = copy },
            Equipment = {},
        }

        Fluid = {
            Get = function(name) return { getFluidTypeString = function() return name end } end,
        }

        local function native(fullType)
            if fullType == "Base.Axe" then
                return {
                    getConditionMax = function() return 10 end,
                    getUsedDelta = function() return 0 end,
                }
            end
            local amount = fullType == "Base.FullMug" and 0.25 or 0
            local primary = amount > 0 and {
                getFluidTypeString = function() return "Water" end,
                getFluidType = function() return "Water" end,
            } or nil
            local container = {
                getAmount = function() return amount end,
                getCapacity = function() return 1 end,
                isInputLocked = function() return false end,
                canPlayerEmpty = function() return true end,
                getPrimaryFluid = function() return primary end,
                getSpecificFluidAmount = function() return amount end,
                canAddFluid = function() return true end,
            }
            return {
                getFluidContainer = function() return container end,
                getConditionMax = function() return 10 end,
                getUsedDelta = function() return 0 end,
            }
        end

        PNC.Equipment.CreateItem = native
        T.load("ProjectHoomans", "shared",
            "PNC/Core/Inventory/PNC_Inventory/PNC_Inventory_Model.lua")
        T.load("ProjectHoomans", "shared",
            "PNC/Core/Inventory/PNC_Inventory/Equipment/PNC_Inventory_Hydration.lua")
        T.load("ProjectHoomans", "shared",
            "PNC/Core/Inventory/PNC_Inventory/PNC_Inventory_Mutations.lua")
        T.load("ProjectHoomans", "shared",
            "PNC/Core/Inventory/PNC_Inventory/PNC_Inventory_WaterContainers.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Inventory/InventoryActions/PNC_InventoryActions.lua")

        local Inventory = PNC.Inventory
        T.equal(type(Inventory.Internal.WaterContainerRuntime), "table",
            "native water adapter loads before water-container rules")
        Inventory.SyncEquipmentFromInventory = function() end
        Inventory.RebuildCaches = function() end
        PNC.Registry = { MarkDirty = function() end }

        local record = {
            id = "npc_water_container",
            archetypeID = "General",
            identitySeed = 1,
            runtime = { inventory = { nextItemSerial = 0, opLog = {} } },
            inventory = {
                revision = 0, cachedWeight = 0, maxWeight = 10, rootMaxWeight = 10,
                equipped = { primary = "axe", secondary = nil, bag = nil },
                worn = {}, attached = {},
                items = {
                    axe = { id = "axe", type = "Base.Axe", stack = 1,
                        container = "root", equipSlot = "primary" },
                    can = { id = "can", type = "Base.EmptyCan", stack = 1,
                        container = "root" },
                },
                containers = { root = { maxWeight = 10, items = { "axe", "can" } } },
                template = { generatorVersion = 3 },
            },
        }

        Inventory.EnsureRecordInventory(record)
        T.equal(record.inventory.equipped.primary, "axe",
            "auto-equipping a water container preserves the primary weapon")
        T.equal(record.inventory.equipped.waterContainer, "can",
            "the only liquid-capable container is auto-equipped")
        T.equal(record.inventory.items.can.equipSlot, "waterContainer",
            "auto-equipped container receives the logical water slot")
        T.truthy(Inventory.IsLiquidContainer(record.inventory.items.can),
            "generic liquid-capable items are detected without a name whitelist")
        T.truthy(Inventory.IsRefillableWaterContainer(record.inventory.items.can),
            "an empty liquid container is refillable")
        local mug = { id = "mug", type = "Base.FullMug", stack = 1,
            container = "root" }
        local mugDescription = Inventory.DescribeLiquidContainer(mug)
        T.truthy(Inventory.IsWaterContainer(mug),
            "a different filled native liquid container is detected without a name whitelist")
        T.truthy(mugDescription and mugDescription.canDrink,
            "a filled native liquid container is drinkable")

        local equip = PNC.InventoryActions.Get("equip_water_container")
        local unequip = PNC.InventoryActions.Get("unequip_water_container")
        T.falsy(PNC.InventoryActions.IsAvailable(
            PNC.InventoryActions.Get("equip_primary"), record,
            record.inventory.items.can),
            "water container cannot overwrite the primary equipment slot")
        T.falsy(PNC.InventoryActions.IsAvailable(equip, record,
            record.inventory.items.can), "already equipped container has no duplicate equip")
        T.truthy(PNC.InventoryActions.IsAvailable(unequip, record,
            record.inventory.items.can), "equipped container exposes unequip")

        Inventory.ClearWaterContainer(record, "test_clear")
        T.equal(record.inventory.equipped.primary, "axe",
            "clearing the water slot leaves primary equipment unchanged")
        T.equal(record.inventory.equipped.waterContainer, nil,
            "water slot clears independently")
        local revisionAfterClear = record.inventory.revision
        Inventory.EnsureRecordInventory(record, { reconcileWaterContainer = false })
        T.equal(record.inventory.equipped.waterContainer, nil,
            "command validation unexpectedly re-equipped the water container")
        T.equal(record.inventory.revision, revisionAfterClear,
            "read-only inventory validation changed the revision")
        Inventory.ReconcileWaterContainer(record)
        T.equal(record.inventory.equipped.waterContainer, "can",
            "explicit water reconciliation did not restore the container slot")
    end)

    T.test("water_hydration_effects", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
        }

        local thirst = 0.80
        local thirstSetCount = 0
        local drinkCount = 0
        local consumeCount = 0
        local refillCount = 0
        local refillResult = true
        local eventCount = 0
        local source = { key = "sink:combined", object = {} }
        local container = { id = "bottle:1", type = "Base.EmptyBottle" }

        PNC = {
            Core = { Now = function() return 1000 end },
            IndividualNeeds = {
                Get = function(_, needType)
                    return needType == "thirst" and thirst or nil
                end,
                Set = function(_, needType, value)
                    if needType ~= "thirst" then return nil end
                    thirst = tonumber(value) or 0
                    thirstSetCount = thirstSetCount + 1
                    return thirst
                end,
                Commands = {
                    ApplyDrink = function(_, relief)
                        drinkCount = drinkCount + 1
                        thirst = thirst - (tonumber(relief.thirst) or 0)
                        return true
                    end,
                },
            },
            WaterHydrationPolicy = {
                GetContext = function(_, options)
                    if options and options.manualOverride == true then
                        return { kind = "MANUAL_OVERRIDE", manualOverride = true }
                    end
                    return { kind = "HOME", baseId = "base:1" }
                end,
            },
            Inventory = {
                GetWaterContainer = function() return container end,
                IsRefillableWaterContainer = function(item)
                    return item == container
                end,
            },
            NearbyWaterService = {
                DesiredLiters = function() return 1 end,
                Consume = function(_, foundSource, liters)
                    T.equal(foundSource, source,
                        "direct drinking consumes the resolved source")
                    consumeCount = consumeCount + 1
                    return true, liters, 0
                end,
                IsFillableFaucet = function() return true end,
            },
            WaterContainerService = {
                IsFillableFaucet = function() return true end,
                Refill = function(_, itemID, foundSource)
                    T.equal(itemID, container.id,
                        "combined hydration refills the selected bottle")
                    T.equal(foundSource, source,
                        "combined hydration reuses the consumed source")
                    refillCount = refillCount + 1
                    if not refillResult then return false, "WATER_REFILL_FAILED" end
                    return true, 1, itemID
                end,
            },
        }

        local Events = require "PsychopatzCore/Events/PC_EventBus"
        local EventTypes = require "PNC/Core/Events/PNC_EventDefinitions"
        Events.subscribe(EventTypes.NPC_WATER_REFILL_DRANK, function()
            eventCount = eventCount + 1
        end, "tests.water_hydration_effects")

        local Effects = T.load("ProjectHoomans", "server",
            "PNC/Needs/NeedFacilityTriggers/PNC_NeedFacilityEffects.lua")
        local record = {
            id = "npc:combined-water", alive = true,
            needs = { thirst = thirst },
            runtime = { facilityActivity = {
                capability = "survival.drink.world",
                resourceKind = "world_water",
                manualOverride = false,
            }},
        }
        local definition = { needEffect = "world_water", effectDelayMs = 0 }
        local state = {
            resource = source, resourceKey = source.key,
            activityItemID = container.id,
            activityItemFullType = container.type,
        }
        local ok, complete, reason, amount = Effects.Tick(
            record, state, definition, 0, 1000)
        T.truthy(ok and complete, "direct source drinking completes")
        T.equal(reason, "NEED_COMPLETE", "combined hydration keeps the completion reason")
        T.equal(amount, 1, "combined hydration reports consumed liters")
        T.equal(consumeCount, 1, "direct drinking consumes water once")
        T.equal(refillCount, 1, "direct drinking fills a carried bottle once")
        T.equal(drinkCount, 0, "successful bottle fill avoids a second drink mutation")
        T.equal(thirst, 0, "successful bottle fill clears thirst")
        T.equal(thirstSetCount, 1, "combined hydration clears thirst once")
        T.equal(eventCount, 1, "combined hydration emits one refill-drink event")
        T.truthy(state.optionalBottleFill,
            "combined hydration records the optional bottle fill")

        -- A refill failure must not roll back the already committed direct drink, and
        -- it must fall back to ordinary thirst relief exactly once.
        thirst = 0.80
        thirstSetCount = 0
        drinkCount = 0
        refillResult = false
        state = { resource = source, resourceKey = source.key }
        ok, complete, reason = Effects.Tick(
            record, state, definition, 0, 1001)
        T.truthy(ok and complete, "direct drinking survives optional fill failure")
        T.equal(consumeCount, 2, "failed optional fill does not repeat direct drinking")
        T.equal(refillCount, 2, "optional fill attempts one transaction")
        T.equal(drinkCount, 1, "optional fill failure falls back to thirst relief")
        T.near(thirst, 0.30, 0.000001,
            "optional fill failure preserves the direct drink relief")
        T.falsy(state.optionalBottleFill,
            "optional fill failure is recorded without failing the drink")

        -- Outside the authorized context, direct drinking remains available but the
        -- opportunistic refill is skipped; only refill movement is location-gated.
        PNC.WaterHydrationPolicy.GetContext = function()
            return nil, "WATER_LOCATION_REQUIRED"
        end
        thirst = 0.80
        drinkCount = 0
        refillResult = true
        state = { resource = source, resourceKey = source.key }
        ok, complete = Effects.Tick(record, state, definition, 0, 1002)
        T.truthy(ok and complete, "direct drinking remains valid away from home")
        T.equal(refillCount, 2, "unauthorized context skips bottle refill")
        T.equal(drinkCount, 1, "unauthorized context uses ordinary thirst relief")
    end)

    T.test("water_hydration_policy", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "server" },
            { "ProjectHoomans", "shared" },
        })

        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
        }

        local atHome = true
        local baseID = "base:1"
        local camped = false
        local record = {
            id = "npc:water-policy", alive = true,
            x = 5, y = 5, z = 0,
            orderSpec = { kind = "follow" },
        }

        PNC = {
            Const = { ORDER_FOLLOW = "follow", ORDER_CAMP = "camp" },
            NearbyWaterService = {},
            NearbyResourceLocator = {},
            NeedFacilityAwayRoutes = {
                IsCampContext = function() return camped end,
            },
            HomeDutyService = {
                GetBase = function() return { id = baseID } end,
                IsAtHome = function() return atHome end,
                IsWithinHome = function(_, _, x)
                    return tonumber(x) and tonumber(x) <= 10
                end,
            },
            CampResourceService = {
                IsWithinCamp = function(_, _, target)
                    return target and tonumber(target.x) and target.x <= 20
                end,
            },
        }

        T.load("ProjectHoomans", "server",
            "PNC/World/NearbyWaterService/PNC_NearbyWaterService_Core.lua")

        local Policy = PNC.WaterHydrationPolicy
        local context = Policy.GetContext(record)
        T.equal(context.kind, "HOME", "home is an automatic refill context")
        T.equal(context.baseId, "base:1", "home context preserves the base identity")

        atHome = false
        context = Policy.GetContext(record)
        T.falsy(context, "an away follower has no automatic refill context")
        local _, awayReason = Policy.GetContext(record)
        T.equal(awayReason, "WATER_LOCATION_REQUIRED",
            "away refill reports the location policy reason")

        camped = true
        context = Policy.GetContext(record)
        T.equal(context.kind, "CAMP", "camp is an automatic refill context")

        camped = false
        local manualContext = Policy.GetContext(record, { manualOverride = true })
        T.equal(manualContext.kind, "MANUAL_OVERRIDE",
            "manual refill bypasses the location policy")
        T.truthy(Policy.IsManualOverride({ manual = true,
            resourceKind = "water_refill" }),
            "legacy manual refill activities remain authorized")
        T.falsy(Policy.IsManualOverride({ manual = true,
            resourceKind = "personal_food" }),
            "manual non-water activities do not bypass water policy")

        atHome = true
        context = Policy.GetContext(record)
        local source = { x = 5, y = 5, z = 0 }
        local target = { x = 30, y = 30, z = 0 }
        local approaches = {
            { x = 30, y = 31, z = 0 },
            { x = 6, y = 5, z = 0 },
        }
        local selected, filtered = Policy.RestrictTargets(
            record, context, source, target, approaches)
        T.equal(selected.x, 6,
            "automatic refills choose an approach that stays inside home")
        T.equal(#filtered, 1,
            "automatic refill movement drops out-of-context approaches")

        local outsideSource = { x = 30, y = 30, z = 0 }
        local _, _, sourceReason = Policy.RestrictTargets(
            record, context, outsideSource, source, { source })
        T.equal(sourceReason, "WATER_SOURCE_OUTSIDE_ALLOWED_CONTEXT",
            "automatic refill rejects a source outside home")

        local manualTarget, manualApproaches = Policy.RestrictTargets(
            record, manualContext, outsideSource, target, approaches)
        T.equal(manualTarget, target,
            "manual refill preserves the requested target")
        T.equal(manualApproaches, approaches,
            "manual refill preserves all approach candidates")

        local allowed, allowedReason = Policy.AllowsActivity(record, {
            waterContextKind = "HOME",
        })
        T.truthy(allowed, "an activity remains valid in its authorized context")
        T.equal(allowedReason, "HOME", "activity validation reports its context")

        atHome = false
        allowed, allowedReason = Policy.AllowsActivity(record, {
            waterContextKind = "HOME",
        })
        T.falsy(allowed, "a home refill stops after leaving home")
        T.equal(allowedReason, "WATER_LOCATION_REQUIRED",
            "context loss has a precise failure reason")
        allowed = Policy.AllowsActivity(record, { waterContextKind = "HOME",
            manualOverride = true })
        T.truthy(allowed, "manual activity remains valid after leaving home")

        camped = true
        allowed, allowedReason = Policy.AllowsActivity(record, {
            waterContextKind = "HOME",
        })
        T.falsy(allowed, "a home activity cannot silently become a camp activity")
        T.equal(allowedReason, "WATER_CONTEXT_CHANGED",
            "context changes are rejected instead of retargeting the activity")

        camped = false
        atHome = true
        baseID = "base:2"
        allowed, allowedReason = Policy.AllowsActivity(record, {
            waterContextKind = "HOME", waterBaseId = "base:1",
        })
        T.falsy(allowed, "a home activity cannot silently change base")
        T.equal(allowedReason, "WATER_CONTEXT_CHANGED",
            "base changes invalidate the captured home refill context")
    end)

    T.test("water_hydration_state", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = {
            FacilityJobs = {},
            FacilityJobsBehaviorInternal = {
                KIND = "facility_activity",
            },
        }

        local Internal = T.load("ProjectHoomans", "shared",
            "PNC/Core/Facilities/FacilityJobsBehavior/PNC_FacilityJobsBehavior_State.lua")
        local state = Internal.Normalize(nil, {
            resourceKind = "water_refill",
            resourceKey = "sink:reload",
            manual = true,
            manualOverride = true,
            waterContextKind = "MANUAL_OVERRIDE",
            waterBaseId = "base:1",
        })

        T.equal(state.resourceKind, "water_refill",
            "normalized refill state keeps its water resource kind")
        T.truthy(state.manual,
            "normalized refill state keeps manual activity authority")
        T.truthy(state.manualOverride,
            "normalized refill state keeps explicit manual override")
        T.equal(state.waterContextKind, "MANUAL_OVERRIDE",
            "normalized refill state keeps hydration context")
        T.equal(state.waterBaseId, "base:1",
            "normalized refill state keeps its base identity")
    end)

    T.test("water_refill", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local function copy(value)
            if type(value) ~= "table" then return value end
            local output = {}
            for key, entry in pairs(value) do output[key] = copy(entry) end
            return output
        end

        local refillLogs = {}
        local payloadSyncCount = 0
        local payloadSyncRecord
        local ownerPlayer = {}
        PNC = {
            Const = {
                GENERATOR_VERSION = 3,
                INVENTORY_OPLOG_MAX = 32,
                INVENTORY_ITEM_STATE_MAX_STRING_LENGTH = 1024,
                INVENTORY_ITEM_STATE_MAX_MODDATA_KEYS = 64,
            },
            Core = {
                DeepCopy = copy,
                LogInfo = function(message) refillLogs[#refillLogs + 1] = message end,
                ResolvePlayerByUsername = function(username)
                    return username == "alice" and ownerPlayer or nil
                end,
            },
            Equipment = {},
            Network = {
                SendCharacterPayload = function(player, receivedRecord)
                    if player == ownerPlayer then payloadSyncCount = payloadSyncCount + 1 end
                    payloadSyncRecord = receivedRecord
                end,
            },
        }
        PNC.PerformanceScalingDiagnostics = {
            InventoryAuditEnabled = true,
            LogInventoryAudit = function(event, fields)
                local output = { "inventory_audit", "event=" .. tostring(event) }
                for _, field in ipairs(fields or {}) do
                    output[#output + 1] = tostring(field)
                end
                refillLogs[#refillLogs + 1] = table.concat(output, " ")
            end,
        }

        local function makeFluidContainer(initialAmount)
            local amount = tonumber(initialAmount) or 0
            local primary
            local container = {}
            function container:getAmount() return amount end
            function container:getCapacity() return 1 end
            function container:isInputLocked() return false end
            function container:canPlayerEmpty() return true end
            function container:getPrimaryFluid() return primary end
            function container:getSpecificFluidAmount(fluid)
                local name = fluid and fluid.getFluidTypeString
                    and fluid:getFluidTypeString() or ""
                local current = primary and primary.getFluidTypeString
                    and primary:getFluidTypeString() or ""
                return name == current and amount or 0
            end
            function container:setCapacity() return true end
            function container:setInputLocked() return true end
            function container:setCanPlayerEmpty() return true end
            function container:Empty() amount, primary = 0, nil; return true end
            function container:addFluid(fluid, value)
                primary, amount = fluid, amount + value
                return true
            end
            function container:adjustAmount(value) amount = value; return true end
            function container:canAddFluid() return true end
            return container
        end

        Fluid = {
            Get = function(name)
                return { getFluidTypeString = function() return name end }
            end,
        }

        local destinationContainer = makeFluidContainer()
        local syncCount = 0
        local destination = {
            getFullType = function() return "Base.EmptyCan" end,
            getFluidContainer = function() return destinationContainer end,
            syncItemFields = function() syncCount = syncCount + 1 end,
        }
        PNC.Equipment.CreateItem = function(fullType)
            if fullType == "Base.EmptyCan" then
                return { getFluidContainer = function() return makeFluidContainer() end }
            end
            return {}
        end

        T.load("ProjectHoomans", "shared",
            "PNC/Core/Inventory/PNC_Inventory/PNC_Inventory_Model.lua")
        T.load("ProjectHoomans", "shared",
            "PNC/Core/Inventory/PNC_Inventory/Equipment/PNC_Inventory_Hydration.lua")
        T.load("ProjectHoomans", "shared",
            "PNC/Core/Inventory/PNC_Inventory/PNC_Inventory_Mutations.lua")
        T.load("ProjectHoomans", "shared",
            "PNC/Core/Inventory/PNC_Inventory/PNC_Inventory_WaterContainers.lua")

        local Inventory = PNC.Inventory
        Inventory.SyncEquipmentFromInventory = function() end
        Inventory.RebuildCaches = function() end
        PNC.Registry = {
            MarkDirty = function() end,
            GetLiveZombie = function() return {
                getInventory = function() return {} end,
            } end,
        }
        PNC.SupplyInventory = {
            Queries = {
                NativeCandidates = function() return {
                    { item = destination, container = {} },
                } end,
            },
        }

        local sourceAmount = 2
        local sourceObject = {
            getFluidAmount = function() return sourceAmount end,
            setWaterAmount = function(_, value) sourceAmount = value end,
        }
        local source = { kind = "faucet", x = 10, y = 10, z = 0,
            key = "sink:10:10:0", object = sourceObject }
        PNC.NearbyWaterService = {
            MAX_REFILL_LITERS = 4,
            IsInfiniteFaucet = function() return false end,
            IsCleanFaucet = function() return true end,
            ResolveFillSource = function() return source end,
            Consume = function(_, _, liters)
                sourceAmount = sourceAmount - liters
                return true, liters, sourceAmount
            end,
        }
        PNC.NearbyResourceLocator = { Invalidate = function() end }

        local Events = require "PsychopatzCore/Events/PC_EventBus"
        local EventTypes = require "PNC/Core/Events/PNC_EventDefinitions"
        local refillEvent
        local refillEventCount = 0
        Events.subscribe(EventTypes.NPC_WATER_REFILLED, function(receivedRecord,
                fullType, amount, sourceKey)
            refillEventCount = refillEventCount + 1
            refillEvent = {
                record = receivedRecord, fullType = fullType, amount = amount,
                sourceKey = sourceKey,
            }
        end, "tests.water_refill")

        local record = {
            id = "npc_refill",
            ownerUsername = "alice",
            runtime = { inventory = { nextItemSerial = 0, opLog = {} } },
            inventory = {
                revision = 0, cachedWeight = 0, maxWeight = 10, rootMaxWeight = 10,
                equipped = { primary = nil, secondary = nil, bag = nil },
                worn = {}, attached = {},
                items = { can = { id = "can", type = "Base.EmptyCan", stack = 1,
                    container = "root" } },
                containers = { root = { maxWeight = 10, items = { "can" } } },
                template = { generatorVersion = 3 },
            },
        }
        Inventory.EnsureRecordInventory(record)
        -- Project Zomboid provides this Java-backed global; the service captures it at
        -- load time, so the harness has to define it before the module is loaded. It
        -- resolves only the live-Java source fixture created further below.
        local javaProbeObject
        getClassSimpleName = function(object)
            if object ~= nil and object == javaProbeObject then return "IsoObject" end
            return nil
        end
        local Service = T.load("ProjectHoomans", "server",
            "PNC/World/PNC_WaterContainerService.lua")

        local admissionOK, admissionReason = Service.CanRefill(record, "can")
        T.truthy(admissionOK, "an empty live liquid container passes refill admission")
        T.equal(admissionReason, "WATER_CONTAINER_REFILLABLE",
            "refill admission reports the accepted reason")
        T.truthy(string.find(refillLogs[#refillLogs],
            "event=refill_admission", 1, true),
            "refill admission emits a dedicated inventory audit event")

        local missingRecord = {
            id = "npc_missing_refill_container",
            runtime = { inventory = { nextItemSerial = 0, opLog = {} } },
            inventory = {
                revision = 0, cachedWeight = 0, maxWeight = 10, rootMaxWeight = 10,
                equipped = { primary = nil, secondary = nil, bag = nil },
                worn = {}, attached = {}, items = {},
                containers = { root = { maxWeight = 10, items = {} } },
                template = { generatorVersion = 3 },
            },
        }
        Inventory.EnsureRecordInventory(missingRecord)
        local missingAdmissionOK, missingAdmissionReason =
            Service.CanRefill(missingRecord, "missing")
        T.falsy(missingAdmissionOK,
            "missing liquid containers fail refill admission without crashing")
        T.equal(missingAdmissionReason, "WATER_CONTAINER_NOT_REFILLABLE",
            "missing liquid containers preserve the precise admission reason")

        local logsBeforeDisabledAdmission = #refillLogs
        PNC.PerformanceScalingDiagnostics.InventoryAuditEnabled = false
        local disabledAdmissionOK = Service.CanRefill(record, "can")
        T.truthy(disabledAdmissionOK,
            "refill admission still works while inventory audit is disabled")
        T.equal(#refillLogs, logsBeforeDisabledAdmission,
            "disabled inventory audit adds no refill admission log")
        PNC.PerformanceScalingDiagnostics.InventoryAuditEnabled = true

        local ok, filled = Service.Refill(record, "can", source)
        T.truthy(ok, "empty generic liquid container refills from a clean source")
        T.equal(filled, 1, "refill is capped by destination capacity")
        T.equal(sourceAmount, 1, "source water is debited exactly once")
        T.equal(Inventory.ResolveItemState(record.inventory.items.can).fluidAmount, 1,
            "compact inventory receives the physical filled-fluid state")
        T.equal(record.inventory.equipped.waterContainer, "can",
            "filled container remains in the one-container equipment slot")
        T.equal(refillEvent.record, record,
            "successful refill emits the refilled NPC record")
        T.equal(refillEvent.fullType, "Base.EmptyCan",
            "successful refill emits the filled container type")
        T.equal(refillEvent.amount, 1,
            "successful refill emits the committed fill amount")
        T.equal(refillEvent.sourceKey, source.key,
            "successful refill emits the source identity")
        T.near(destinationContainer:getAmount(), 1, 0.000001,
            "successful refill mutates the physical native item")
        T.truthy(syncCount >= 1, "successful refill synchronizes the native item")
        T.equal(payloadSyncCount, 1,
            "successful refill pushes the committed compact inventory to the owner")
        T.equal(payloadSyncRecord, record,
            "inventory payload refresh targets the refilled NPC record")

        destinationContainer:adjustAmount(0.25)
        record.inventory.items.can.itemState = {
            fluidAmount = 0.25,
            fluidCapacity = 1,
            fluidPrimaryType = "Water",
            fluids = {{ type = "Water", amount = 0.25 }},
        }
        sourceAmount = 2
        ok, filled = Service.Refill(record, "can", source)
        T.truthy(ok, "partially filled container refills without losing existing water: "
            .. tostring(filled))
        T.equal(filled, 0.75, "partial refill only consumes free capacity")
        T.equal(sourceAmount, 1.25, "partial refill debits only the free capacity")
        T.equal(Inventory.ResolveItemState(record.inventory.items.can).fluidAmount, 1,
            "partial refill preserves the existing liquid amount")
        T.near(destinationContainer:getAmount(), 1, 0.000001,
            "partial refill keeps physical and compact amounts synchronized")

        -- A full container is a precise, non-mutating rejection.
        destinationContainer:adjustAmount(1)
        record.inventory.items.can.itemState = {
            fluidAmount = 1, fluidCapacity = 1, fluidPrimaryType = "Water",
            fluids = {{ type = "Water", amount = 1 }},
        }
        sourceAmount = 2
        local revisionBeforeFull = record.inventory.revision
        local eventsBeforeFull = refillEventCount
        ok, reason = Service.Refill(record, "can", source)
        T.falsy(ok, "a full container is rejected before source mutation")
        T.equal(reason, "WATER_CONTAINER_FULL",
            "a full container returns the precise refill reason")
        T.equal(sourceAmount, 2, "full-container rejection does not debit the source")
        T.equal(destinationContainer:getAmount(), 1,
            "full-container rejection does not mutate the physical item")
        T.equal(Inventory.ResolveItemState(record.inventory.items.can).fluidAmount, 1,
            "full-container rejection does not mutate compact inventory")
        T.equal(record.inventory.revision, revisionBeforeFull,
            "full-container rejection does not advance inventory revision")
        T.equal(refillEventCount, eventsBeforeFull,
            "full-container rejection emits no success journal event")
        T.truthy(string.find(refillLogs[#refillLogs],
            "failureReason=WATER_CONTAINER_FULL", 1, true),
            "full-container failure log preserves the exact failure reason")
        T.truthy(string.find(refillLogs[#refillLogs],
            "compactFreeCapacity=0", 1, true),
            "full-container failure log includes compact capacity state")

        -- If the compact entry is stale, reconcile it from the authoritative native
        -- item before returning the full-container rejection.
        record.inventory.items.can.itemState = {
            fluidAmount = 0, fluidCapacity = 1, fluidPrimaryType = "Water",
            fluids = {},
        }
        local revisionBeforeReconcile = record.inventory.revision
        local reconcileOK, reconcileReason = Service.Refill(record, "can", source)
        T.falsy(reconcileOK, "physical full bottle still rejects refill")
        T.equal(reconcileReason, "WATER_CONTAINER_FULL",
            "physical full rejection keeps its reason")
        T.equal(record.inventory.items.can.itemState.fluidAmount, 1,
            "physical full state repairs compact amount")
        T.equal(Inventory.ResolveItemState(record.inventory.items.can).fluidAmount, 1,
            "physical full state is visible through the effective compact state")
        T.truthy(Inventory.DescribeLiquidContainer(record.inventory.items.can).canDrink,
            "reconciled physical full state is eligible for drinking")
        T.truthy(record.inventory.revision > revisionBeforeReconcile,
            "compact reconciliation advances inventory revision")

        local NeedFacilityEffects = T.load("ProjectHoomans", "server",
            "PNC/Needs/NeedFacilityTriggers/PNC_NeedFacilityEffects.lua")
        record.runtime.facilityActivity = {
            capability = "water_refill",
            resourceKind = "water_refill",
            resource = source,
            resourceKey = source.key,
            activityItemID = "can",
            manual = false,
        }

        -- A successful facility refill is also the NPC's drink action. The logical
        -- need update and its journal event must happen once, after the physical
        -- transaction commits.
        destinationContainer:adjustAmount(0)
        record.inventory.items.can.itemState = {
            fluidAmount = 0, fluidCapacity = 1, fluidPrimaryType = nil,
            fluids = {},
        }
        sourceAmount = 2
        local thirst = 0.60
        local thirstSetCount = 0
        local autoDrinkEvent
        local autoDrinkEventCount = 0
        PNC.IndividualNeeds = {
            Get = function(_, needType)
                return needType == "thirst" and thirst or nil
            end,
            Set = function(_, needType, value)
                if needType ~= "thirst" then return nil, "invalid_need" end
                thirst = tonumber(value) or 0
                thirstSetCount = thirstSetCount + 1
                return thirst
            end,
        }
        Events.subscribe(EventTypes.NPC_WATER_REFILL_DRANK, function(receivedRecord,
                fullType, thirstBefore, amount, sourceKey)
            autoDrinkEventCount = autoDrinkEventCount + 1
            autoDrinkEvent = {
                record = receivedRecord, fullType = fullType,
                thirstBefore = thirstBefore, amount = amount, sourceKey = sourceKey,
            }
        end, "tests.water_refill_drink")
        local successfulEffectState = {
            effectReadyAt = 0,
            effectAttempted = false,
            activityItemID = "can",
            activityItemFullType = "Base.EmptyCan",
            resource = source,
            resourceKey = source.key,
        }
        local successfulEffectOK, successfulEffectComplete, successfulEffectReason,
            successfulEffectAmount =
            NeedFacilityEffects.Tick(record, successfulEffectState, {
                needEffect = "water_refill",
                effectDelayMs = 0,
            }, 0, 1)
        T.truthy(successfulEffectOK, "successful refill effect reports success")
        T.truthy(successfulEffectComplete, "successful refill effect completes once")
        T.equal(successfulEffectReason, "WATER_REFILL_COMPLETE",
            "successful refill effect preserves the completion reason")
        T.equal(successfulEffectAmount, 1,
            "successful refill effect reports committed liters")
        T.equal(thirst, 0, "successful refill clears the NPC thirst need")
        T.equal(thirstSetCount, 1, "successful refill clears thirst exactly once")
        T.equal(autoDrinkEventCount, 1,
            "successful refill emits one combined refill-drink event")
        T.equal(autoDrinkEvent.record, record,
            "combined refill-drink event targets the refilled NPC")
        T.equal(autoDrinkEvent.fullType, "Base.EmptyCan",
            "combined refill-drink event stores the container type")
        T.equal(autoDrinkEvent.thirstBefore, 0.60,
            "combined refill-drink event stores thirst before clearing")
        T.equal(autoDrinkEvent.amount, 1,
            "combined refill-drink event stores the committed fill amount")
        T.equal(autoDrinkEvent.sourceKey, source.key,
            "combined refill-drink event stores the source identity")
        T.equal(sourceAmount, 1,
            "successful refill effect debits the source once")
        local repeatOK, repeatComplete = NeedFacilityEffects.Tick(record,
            successfulEffectState, { needEffect = "water_refill", effectDelayMs = 0 },
            0, 2)
        T.truthy(repeatOK, "completed refill effect remains safely acknowledged")
        T.falsy(repeatComplete, "completed refill effect is not applied twice")
        T.equal(thirstSetCount, 1,
            "completed refill effect does not clear thirst a second time")
        T.equal(autoDrinkEventCount, 1,
            "completed refill effect does not journal a second drink")

        -- The later full-container rejection remains a physical failure and must not
        -- clear thirst or emit the combined drink event.
        local effectOK, effectComplete, effectReason = NeedFacilityEffects.Tick(record, {
            effectReadyAt = 0,
            effectAttempted = false,
        }, {
            needEffect = "water_refill",
            effectDelayMs = 0,
        }, 0, 1)
        T.falsy(effectOK, "effect boundary reports failed refill")
        T.truthy(effectComplete, "failed refill requests scene completion")
        T.equal(effectReason, "WATER_CONTAINER_FULL",
            "effect boundary preserves transaction failure reason")
        T.equal(thirstSetCount, 1,
            "failed refill does not clear the NPC thirst need")
        T.equal(autoDrinkEventCount, 1,
            "failed refill does not emit the combined drink event")

        -- If source consumption fails after destination mutation, both sides roll
        -- back and no journal event is emitted.
        destinationContainer:adjustAmount(0.25)
        record.inventory.items.can.itemState = {
            fluidAmount = 0.25, fluidCapacity = 1, fluidPrimaryType = "Water",
            fluids = {{ type = "Water", amount = 0.25 }},
        }
        sourceAmount = 2
        local originalConsume = PNC.NearbyWaterService.Consume
        PNC.NearbyWaterService.Consume = function(_, _, liters)
            sourceAmount = sourceAmount - liters
            return false, "WATER_FILL_SOURCE_NOT_MUTABLE", 0, {
                sourceMutationAPI = "test_partial_debit",
                sourceConsumedAmount = liters,
            }
        end
        local compactBeforeRollback = Inventory.ResolveItemState(
            record.inventory.items.can).fluidAmount
        local eventsBeforeRollback = refillEventCount
        ok, reason = Service.Refill(record, "can", source)
        PNC.NearbyWaterService.Consume = originalConsume
        T.falsy(ok, "a failed source transaction is rejected")
        T.equal(reason, "WATER_FILL_SOURCE_NOT_MUTABLE",
            "source failure reason propagates from the refill transaction")
        T.equal(sourceAmount, 2, "failed source consumption rolls the source back")
        T.near(destinationContainer:getAmount(), 0.25, 0.000001,
            "failed source consumption rolls the physical destination back")
        T.equal(Inventory.ResolveItemState(record.inventory.items.can).fluidAmount,
            compactBeforeRollback,
            "failed source consumption rolls compact inventory back")
        T.equal(refillEventCount, eventsBeforeRollback,
            "failed source consumption emits no success journal event")
        T.truthy(string.find(refillLogs[#refillLogs],
            "destinationPhysicalRollback=true", 1, true),
            "failed refill log records physical rollback")
        T.truthy(string.find(refillLogs[#refillLogs],
            "destinationCompactRollback=true", 1, true),
            "failed refill log records compact rollback")
        T.truthy(string.find(refillLogs[#refillLogs],
            "sourceRollback=true", 1, true),
            "failed refill log records source rollback")

        -- Regression: the refill audit resolves the source class name from a live Java
        -- object. Project Zomboid exposes Java members through a curated allowlist, so
        -- reading an unexposed member raises a Java RuntimeException instead of
        -- returning nil; a Lua-table stand-in hides that. This source behaves like the
        -- live IsoObject: only real members resolve, anything else raises.
        local javaSourceMembers = {
            getFluidAmount = function() return 2 end,
            setWaterAmount = function() end,
        }
        local javaSourceObject = setmetatable({}, {
            __index = function(_, member)
                local resolved = javaSourceMembers[member]
                if resolved ~= nil then return resolved end
                error("attempted index: " .. tostring(member)
                    .. " of non-table: class zombie.iso.IsoObject", 2)
            end,
        })
        local javaSource = { kind = "faucet", x = 10, y = 10, z = 0,
            key = "sink:12:10:0", object = javaSourceObject }
        javaProbeObject = javaSourceObject

        local function resetJavaRefillState()
            destinationContainer:adjustAmount(0)
            record.inventory.items.can.itemState = {
                fluidAmount = 0, fluidCapacity = 1, fluidPrimaryType = "Water",
                fluids = {},
            }
            sourceAmount = 2
        end

        resetJavaRefillState()
        local javaCallOK, javaRefillOK, javaFilled =
            pcall(Service.Refill, record, "can", javaSource)
        T.truthy(javaCallOK,
            "an unexposed Java member does not abort the refill transaction")
        T.truthy(javaRefillOK, "a live Java source object still refills the container")
        T.equal(javaFilled, 1, "a live Java source object fills the free capacity")
        T.truthy(string.find(refillLogs[#refillLogs],
            "sourceObjectType=IsoObject", 1, true),
            "refill audit resolves the Java source class name")

        -- Without the Java helper the audit falls back to member probes on the same
        -- object; those reads are unexposed too and must stay contained.
        javaProbeObject = nil
        resetJavaRefillState()
        javaCallOK, javaRefillOK, javaFilled =
            pcall(Service.Refill, record, "can", javaSource)
        T.truthy(javaCallOK,
            "guarded member probing never leaks a Java index failure")
        T.truthy(javaRefillOK,
            "a live Java source object refills without the class-name helper")
        T.equal(javaFilled, 1,
            "fallback member probing still transfers the free capacity")
    end)

    T.test("water_utility", function()
        -- uses shared kernel T
        local definitionsSource = T.read(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Settlement/PNC_FacilityDefinitions.lua"
        )
        local settlementSource = T.read(
            "ProjectHoomans",
            "server",
            "PNC/Settlement/PNC_Settlement.lua"
        )
        T.falsy(definitionsSource:find("PNC_FacilityDefinitions_Water", 1, true),
            "settlement definitions no longer load the water facility")
        T.falsy(settlementSource:find("PNC_WaterUtilityService", 1, true),
            "settlement no longer loads the abstract water utility")
    end)

    T.test("weather_dressing", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "server" },
            { "ProjectHoomans", "shared" },
            { "PsychopatzCore", "shared" },
        })

        local now = 10000
        PNC = {
            Core = {
                Now = function() return now end,
                IsAuthority = function() return true end,
                DeepCopy = function(v)
                    if type(v) ~= "table" then return v end
                    local out = {}
                    for k, val in pairs(v) do out[k] = val end
                    return out
                end,
            },
            Const = { PRESENCE_LIVE = "live" },
        }

        local scriptItems = {
            ["Base.PonchoGreen"] = {
                getBodyLocation = function() return "Jacket" end,
                getInsulation = function() return 0.25 end,
                getWaterResistance = function() return 0.95 end,
                getBiteDefense = function() return 0 end,
                getScratchDefense = function() return 0 end,
            },
            ["Base.Jacket_Padded"] = {
                getBodyLocation = function() return "Jacket" end,
                getInsulation = function() return 0.90 end,
                getWaterResistance = function() return 0.40 end,
                getBiteDefense = function() return 0 end,
                getScratchDefense = function() return 10 end,
            },
            ["Base.Tshirt_DefaultTEXTURE"] = {
                getBodyLocation = function() return "Tshirt" end,
                getInsulation = function() return 0.15 end,
                getWaterResistance = function() return 0.10 end,
                getBiteDefense = function() return 0 end,
                getScratchDefense = function() return 0 end,
            },
        }

        ScriptManager = {
            instance = {
                getItem = function(_, ft) return scriptItems[ft] end,
            },
        }

        local Appearance = T.load("ProjectHoomans", "shared",
            "PNC/Core/Identity/PNC_Identity_Appearance.lua")

        local visualRefreshes = 0
        PNC.Visuals = {
            ApplyResolvedAppearance = function()
                visualRefreshes = visualRefreshes + 1
            end,
        }

        local Weather = T.load("ProjectHoomans", "server",
            "PNC/World/PNC_WeatherDressingService.lua")
        Weather.Reset()

        -- 1. Weather band hysteresis
        local band, rev1 = Weather.SampleWeather(now, { tempC = 18, rain = 0.0 })
        T.equal(band, "NORMAL", "mild dry weather is NORMAL")

        band = Weather.SampleWeather(now + 10000, { tempC = 16, rain = 0.35 })
        T.equal(band, "RAIN", "rain >= 0.25 enters RAIN band")

        band = Weather.SampleWeather(now + 20000, { tempC = 16, rain = 0.18 })
        T.equal(band, "RAIN", "rain hysteresis holds RAIN above 0.12")

        band = Weather.SampleWeather(now + 30000, { tempC = 16, rain = 0.05 })
        T.equal(band, "NORMAL", "rain <= 0.12 exits back to NORMAL")

        band = Weather.SampleWeather(now + 40000, { tempC = 5.0, rain = 0.0 })
        T.equal(band, "COLD", "temp <= 8C enters COLD band")

        band = Weather.SampleWeather(now + 50000, { tempC = 10.0, rain = 0.0 })
        T.equal(band, "COLD", "cold hysteresis holds COLD below 11C")

        band = Weather.SampleWeather(now + 60000, { tempC = 29.0, rain = 0.0 })
        T.equal(band, "HOT", "temp >= 28C enters HOT band")

        -- 2. Non-player-owned NPC: ephemeral overlay + clean revert to default
        local outdoorBody = {
            getCurrentSquare = function()
                return { isOutside = function() return true end }
            end,
        }
        local roamer = {
            id = "roam_1",
            alive = true,
            presenceState = "live",
            identitySeed = 0,
            appearance = { outfit = { mode = "random" }, slots = {} },
            runtime = {},
        }

        Weather.SampleWeather(now + 70000, { tempC = 15, rain = 0.40 })
        local changed = Weather.EvaluateNPC(roamer, outdoorBody, now + 70000)
        T.truthy(changed, "roamer applies ephemeral rain overlay")
        T.truthy(roamer.runtime.weatherOverlay ~= nil, "ephemeral overlay set in runtime")
        local resolvedRain = Appearance.Resolve(roamer, { "Base.Tshirt_DefaultTEXTURE" })
        T.equal(#resolvedRain.items, 2, "resolved appearance includes default shirt + rain poncho")
        T.equal(resolvedRain.items[2], "Base.PonchoGreen", "deterministic poncho added")

        -- Steady-state O(1) skip
        local changedAgain = Weather.EvaluateNPC(roamer, outdoorBody, now + 71000)
        T.falsy(changedAgain, "unchanged weather revision skips in O(1)")

        -- Weather clears -> instant revert to default outfit
        Weather.SampleWeather(now + 80000, { tempC = 18, rain = 0.0 })
        local reverted = Weather.EvaluateNPC(roamer, outdoorBody, now + 80000)
        T.truthy(reverted, "roamer reverts when rain stops")
        T.falsy(roamer.runtime.weatherOverlay, "ephemeral overlay cleared")
        local resolvedNormal = Appearance.Resolve(roamer, { "Base.Tshirt_DefaultTEXTURE" })
        T.equal(#resolvedNormal.items, 1, "reverted appearance restores exact default outfit")
        T.equal(resolvedNormal.items[1], "Base.Tshirt_DefaultTEXTURE", "default item preserved")

        -- 3. Player-owned colonist: strictly uses owned personal inventory + faction storage
        local wornCalls = 0
        local unwearCalls = 0
        local colonistInv = {
            items = {
                ["item_rain_1"] = { id = "item_rain_1", type = "Base.PonchoGreen", wornSlot = nil },
            },
            worn = {},
        }
        local nextItemSeq = 10
        PNC.Inventory = {
            EnsureRecordInventory = function(rec) return rec._inv end,
            SetWorn = function(rec, itemId, slot)
                wornCalls = wornCalls + 1
                rec._inv.worn[slot] = itemId
                rec._inv.items[itemId].wornSlot = slot
                return true
            end,
            ClearWorn = function(rec, itemId)
                unwearCalls = unwearCalls + 1
                local it = rec._inv.items[itemId]
                if it and it.wornSlot then
                    rec._inv.worn[it.wornSlot] = nil
                    it.wornSlot = nil
                end
                return true
            end,
            AddItems = function(rec, specs)
                local ids = {}
                for i = 1, #specs do
                    nextItemSeq = nextItemSeq + 1
                    local id = "borrowed_" .. tostring(nextItemSeq)
                    local item = { id = id, type = specs[i].type, wornSlot = nil }
                    rec._inv.items[id] = item
                    ids[#ids + 1] = id
                end
                return true, nil, ids
            end,
            RemoveItems = function(rec, ids)
                for i = 1, #ids do rec._inv.items[ids[i]] = nil end
                return true
            end,
        }

        local colonist = {
            id = "col_1",
            alive = true,
            recruited = true,
            colonyOwned = true,
            factionID = "fac_1",
            presenceState = "live",
            runtime = {},
            _inv = colonistInv,
        }

        Weather.SampleWeather(now + 90000, { tempC = 14, rain = 0.50 })
        local colChanged = Weather.EvaluateNPC(colonist, outdoorBody, now + 90000)
        T.truthy(colChanged, "colonist equips owned poncho from personal inventory")
        T.falsy(colonist.runtime.weatherOverlay, "player-owned colonist never uses fake overlay")
        T.equal(colonistInv.worn.Jacket, "item_rain_1", "owned poncho is worn in Jacket slot")

        -- Revert back to personal inventory when rain stops
        Weather.SampleWeather(now + 100000, { tempC = 18, rain = 0.0 })
        Weather.EvaluateNPC(colonist, outdoorBody, now + 100000)
        T.falsy(colonistInv.worn.Jacket, "colonist unwears poncho when rain ends")
        T.truthy(colonistInv.items["item_rain_1"] ~= nil, "owned poncho remains in personal inventory")

        -- 4. Player-owned colonist borrows from faction storage when personal inventory lacks cold coat
        local C = require "PsychopatzCore/Inventory/PsychopatzInventoryConstants"
        local storageRecords = {
            { [C.TYPE_ID] = "Base.Jacket_Padded", [C.QUANTITY] = 1 },
        }
        local storage = {
            id = "stor_1",
            inventory = {
                records = storageRecords,
            },
        }
        local borrowEvents = {}
        local returnEvents = {}
        PNC.ColonyStorageRepository = {
            ByID = { stor_1 = storage },
            PrimaryByFaction = { fac_1 = storage },
            MarkDirty = function() end,
        }
        PNC.ColonyStorageService = {
            BorrowItemForNPC = function(stor, rec, typeKey, reason)
                for i = 1, #stor.inventory.records do
                    if stor.inventory.records[i][C.TYPE_ID] == typeKey and stor.inventory.records[i][C.QUANTITY] >= 1 then
                        stor.inventory.records[i][C.QUANTITY] = stor.inventory.records[i][C.QUANTITY] - 1
                        local ok, _, ids = PNC.Inventory.AddItems(rec, { { type = typeKey, stack = 1 } })
                        if not ok then return false, "add_failed" end
                        borrowEvents[#borrowEvents + 1] = { reason = reason, typeKey = typeKey }
                        return true, "borrowed", { itemId = ids[1], storageId = stor.id }
                    end
                end
                return false, "item_unavailable"
            end,
            ReturnItemFromNPC = function(storageId, rec, itemId, reason)
                local stor = PNC.ColonyStorageRepository.ByID[storageId]
                local item = rec._inv.items[itemId]
                if not stor or not item then return false, "missing" end
                PNC.Inventory.RemoveItems(rec, { itemId })
                stor.inventory.records[#stor.inventory.records + 1] = { [C.TYPE_ID] = item.type, [C.QUANTITY] = 1 }
                returnEvents[#returnEvents + 1] = { reason = reason, fullType = item.type }
                return true, "deposited"
            end,
        }

        Weather.SampleWeather(now + 110000, { tempC = 3.0, rain = 0.0 })
        local coldChanged = Weather.EvaluateNPC(colonist, outdoorBody, now + 110000)
        T.truthy(coldChanged, "colonist borrows padded jacket from faction storage in cold weather")
        T.equal(storageRecords[1][C.QUANTITY], 0, "jacket withdrawn from faction storage")
        T.truthy(colonistInv.worn.Jacket ~= nil, "borrowed jacket is worn")

        -- Weather warms -> returns borrowed jacket to faction storage
        Weather.SampleWeather(now + 120000, { tempC = 19.0, rain = 0.0 })
        Weather.EvaluateNPC(colonist, outdoorBody, now + 120000)
        T.falsy(colonistInv.worn.Jacket, "borrowed jacket unworn when warm")
        T.equal(#storageRecords, 2, "borrowed jacket returned to faction storage")
    end)
end)

return T.finish("presence_body.presence_body_kilo")
