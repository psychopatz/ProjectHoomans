-- Self-registering ProjectHoomans scene Director entries.
-- Core entries register from PsychopatzCore/ConvoEngine/Index/Director;
-- secondary indexes compile automatically in DirectorIndex.

require "PsychopatzCore/ConvoEngine/Index/Director"
local DirectorIndex = require "PsychopatzCore/ConvoEngine/DirectorIndex"

DirectorIndex.Define({
    owner = "ProjectHoomans",
    entries = {
        ["behavior.scene_excursion_acknowledge"] = {
            act = "ACKNOWLEDGE", mode = "one_shot", baseRelevance = 1, continuationMode = "terminate",
            domain = "scene", domainPath = "scene/excursion", activities = { "excursion" },
            module = "PNC/ConvoEngine/Behavior/Scene/Excursion",
            stimuli = { "NPC_SEMANTIC_ACT" }, requiredFacts = { "stimulus.semantic.intent" },
        },
        ["behavior.scene_excursion_departing"] = {
            act = "EXCURSION_STATUS_REPORT", mode = "one_shot", baseRelevance = 1, continuationMode = "emit",
            domain = "scene", domainPath = "scene/excursion", activities = { "excursion" },
            module = "PNC/ConvoEngine/Behavior/Scene/Excursion",
            stimuli = { "TASK_EVENT" }, requiredFacts = { "stimulus.semantic.intent" },
        },
        ["behavior.scene_excursion_failed"] = {
            act = "EXCURSION_STATUS_REPORT", mode = "one_shot", baseRelevance = 1, continuationMode = "emit",
            domain = "scene", domainPath = "scene/excursion", activities = { "excursion" },
            module = "PNC/ConvoEngine/Behavior/Scene/Excursion",
            stimuli = { "TASK_EVENT" }, requiredFacts = { "stimulus.semantic.intent" },
        },
        ["behavior.scene_excursion_home"] = {
            act = "EXCURSION_STATUS_REPORT", mode = "one_shot", baseRelevance = 1, continuationMode = "emit",
            domain = "scene", domainPath = "scene/excursion", activities = { "excursion" },
            module = "PNC/ConvoEngine/Behavior/Scene/Excursion",
            stimuli = { "TASK_EVENT" }, requiredFacts = { "stimulus.semantic.intent" },
        },
        ["behavior.scene_excursion_preparing"] = {
            act = "EXCURSION_STATUS_REPORT", mode = "one_shot", baseRelevance = 1, continuationMode = "emit",
            domain = "scene", domainPath = "scene/excursion", activities = { "excursion" },
            module = "PNC/ConvoEngine/Behavior/Scene/Excursion",
            stimuli = { "TASK_EVENT" }, requiredFacts = { "stimulus.semantic.intent" },
        },
        ["behavior.scene_excursion_returning"] = {
            act = "EXCURSION_STATUS_REPORT", mode = "one_shot", baseRelevance = 1, continuationMode = "emit",
            domain = "scene", domainPath = "scene/excursion", activities = { "excursion" },
            module = "PNC/ConvoEngine/Behavior/Scene/Excursion",
            stimuli = { "TASK_EVENT" }, requiredFacts = { "stimulus.semantic.intent" },
        },
        ["behavior.scene_grounded_news_share"] = {
            act = "SHARE_NEWS", mode = "one_shot", baseRelevance = 1, continuationMode = "emit",
            domain = "scene", domainPath = "scene/news",
            module = "PNC/ConvoEngine/Behavior/Scene/News",
            stimuli = { "AMBIENT_SOCIAL_OPPORTUNITY" }, topics = { "news" },
            requiredFacts = { "stimulus.semantic.intent" },
        },
        ["behavior.scene_horde_prompt"] = {
            act = "COMBAT_HORDE_PROMPT", mode = "one_shot", baseRelevance = 1, continuationMode = "emit",
            domain = "scene", domains = { "combat", "scene" }, domainPath = "scene/horde",
            events = { "horde_detected" }, module = "PNC/ConvoEngine/Behavior/Scene/Horde",
            stimuli = { "DANGER_CHANGED" }, topics = { "horde_threat" },
            requiredFacts = { "stimulus.semantic.intent" },
        },
        ["behavior.scene_horde_reply_brave"] = {
            act = "COMBAT_HORDE_REPLY", mode = "one_shot", baseRelevance = 1, continuationMode = "terminate",
            domain = "scene", domains = { "combat", "scene" }, domainPath = "scene/horde",
            events = { "horde_detected" }, module = "PNC/ConvoEngine/Behavior/Scene/Horde",
            stimuli = { "NPC_SEMANTIC_ACT" }, topics = { "horde_threat" },
            requiredFacts = { "actor.disposition.confidence", "stimulus.semantic.intent" },
        },
        ["behavior.scene_horde_reply_cautious"] = {
            act = "COMBAT_HORDE_REPLY", mode = "one_shot", baseRelevance = 1, continuationMode = "terminate",
            domain = "scene", domains = { "combat", "scene" }, domainPath = "scene/horde",
            events = { "horde_detected" }, module = "PNC/ConvoEngine/Behavior/Scene/Horde",
            stimuli = { "NPC_SEMANTIC_ACT" }, topics = { "horde_threat" },
            requiredFacts = { "actor.disposition.confidence", "stimulus.semantic.intent" },
        },
        ["behavior.scene_horde_reply_steady"] = {
            act = "COMBAT_HORDE_REPLY", mode = "one_shot", baseRelevance = 0.65, continuationMode = "terminate",
            domain = "scene", domains = { "combat", "scene" }, domainPath = "scene/horde",
            events = { "horde_detected" }, module = "PNC/ConvoEngine/Behavior/Scene/Horde",
            stimuli = { "NPC_SEMANTIC_ACT" }, topics = { "horde_threat" },
            requiredFacts = { "stimulus.semantic.intent" },
        },
        ["behavior.scene_news_followup"] = {
            act = "ASK_NEWS_FOLLOWUP", mode = "one_shot", baseRelevance = 0.45, continuationMode = "emit",
            domain = "scene", domainPath = "scene/news",
            module = "PNC/ConvoEngine/Behavior/Scene/News",
            stimuli = { "NPC_SEMANTIC_ACT" }, topics = { "news" },
            requiredFacts = { "actor.disposition.sociability", "stimulus.semantic.intent" },
        },
        ["behavior.scene_news_followup_answer"] = {
            act = "ANSWER_NEWS", mode = "one_shot", baseRelevance = 1, continuationMode = "terminate",
            domain = "scene", domainPath = "scene/news",
            module = "PNC/ConvoEngine/Behavior/Scene/News",
            stimuli = { "NPC_SEMANTIC_ACT" }, topics = { "news" },
            requiredFacts = { "stimulus.semantic.intent" },
        },
        ["behavior.scene_post_combat_clear"] = {
            act = "POST_COMBAT_REACTION", mode = "one_shot", baseRelevance = 1, continuationMode = "terminate",
            domain = "scene", domains = { "combat", "scene" }, domainPath = "scene/post_combat",
            events = { "combat_event" }, module = "PNC/ConvoEngine/Behavior/Scene/PostCombat",
            stimuli = { "DANGER_CHANGED" }, requiredFacts = { "stimulus.semantic.intent" },
        },
        ["behavior.scene_task_work_assigned"] = {
            act = "TASK_WORK_STATUS", mode = "one_shot", baseRelevance = 1, continuationMode = "terminate",
            domain = "scene", domains = { "scene", "task" }, domainPath = "scene/task_work",
            activities = { "task_work" }, module = "PNC/ConvoEngine/Behavior/Scene/TaskWork",
            stimuli = { "TASK_EVENT" }, requiredFacts = { "stimulus.semantic.intent" },
        },
        ["behavior.scene_task_work_completed"] = {
            act = "TASK_WORK_STATUS", mode = "one_shot", baseRelevance = 1, continuationMode = "terminate",
            domain = "scene", domains = { "scene", "task" }, domainPath = "scene/task_work",
            activities = { "task_work" }, module = "PNC/ConvoEngine/Behavior/Scene/TaskWork",
            stimuli = { "TASK_EVENT" }, requiredFacts = { "stimulus.semantic.intent" },
        },
    },
})

return DirectorIndex.View
