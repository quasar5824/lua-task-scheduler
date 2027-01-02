local TaskBuilder = {}
TaskBuilder.__index = TaskBuilder

local function is_task(value)
    return type(value) == "table" and value.id ~= nil
end

local function append_unique(list, value)
    for i = 1, #list do
        if list[i] == value then
            return
        end
    end
    list[#list + 1] = value
end

local function collect_indices(value)
    local indices = {}
    for key in pairs(value) do
        if type(key) == "number" and key > 0 and key == math.floor(key) then
            indices[#indices + 1] = key
        end
    end
    table.sort(indices)
    return indices
end

local function has_contiguous_indices(indices)
    if #indices == 0 then
        return false
    end
    for i = 1, #indices do
        if indices[i] ~= i then
            return false
        end
    end
    return true
end

local function is_varargs_wrapper(value)
    if type(value) ~= "table" then
        return false
    end

    for _, item in pairs(value) do
        if item ~= true and item ~= false and item ~= nil then
            return false
        end
    end

    local indices = collect_indices(value)
    local key_count = 0
    for _ in pairs(value) do
        key_count = key_count + 1
    end

    if #indices == 0 or #indices ~= key_count then
        return false
    end

    -- Varargs wrappers use contiguous positive integer keys. Sparse
    -- boolean-only tables are treated as sets of their integer keys.
    for i = 1, #indices do
        if indices[i] ~= i then
            return false
        end
    end

    return true
end

local function sorted_keys(value)
    local keys = {}
    for key in pairs(value) do
        keys[#keys + 1] = key
    end
    table.sort(keys, function(a, b)
        local ta, tb = type(a), type(b)
        if ta ~= tb then
            return ta < tb
        end
        if ta == "number" then
            return a < b
        end
        return tostring(a) < tostring(b)
    end)
    return keys
end

local function collect_values(values)
    local result = {}
    local visited = {}
    local seen_values = {}

    if values == nil or values == false or values == true then
        return result
    end

    if is_task(values) or (type(values) == "table" and type(values.add_task) == "function") then
        result[1] = values
        return result
    end

    if type(values) ~= "table" then
        result[1] = values
        return result
    end

    local function visit(value)
        if value == nil or value == false or value == true then
            return
        end

        if type(value) ~= "table" or is_task(value) or (type(value) == "table" and type(value.add_task) == "function") then
            if not seen_values[value] then
                seen_values[value] = true
                result[#result + 1] = value
            end
            return
        end

        if visited[value] then
            return
        end
        visited[value] = true

        -- Boolean-valued tables are treated as sets, using their keys as items.
        -- This check takes precedence over array-index handling so that false
        -- values are normalized consistently in set-style collections.
        local set_style = true
        for _, item in pairs(value) do
            if item ~= true and item ~= false and item ~= nil then
                set_style = false
                break
            end
        end

        local indices = collect_indices(value)
        local key_count = 0
        for _ in pairs(value) do
            key_count = key_count + 1
        end

        if set_style then
            -- A boolean-only table with positive integer keys is a varargs
            -- wrapper, not a set of integer items.
            if not is_varargs_wrapper(value) then
                for _, key in ipairs(sorted_keys(value)) do
                    if key ~= nil and key ~= false and key ~= true and value[key] then
                        visit(key)
                    end
                end
            end
        elseif has_contiguous_indices(indices) and #indices == key_count then
            for i = 1, #indices do
                local item = value[indices[i]]
                if item ~= nil and item ~= true and item ~= false then
                    visit(item)
                end
            end
        else
            -- Empty tables represent empty collections, not values to schedule.
            if next(value) == nil then
                return
            end

            -- Support map-style collections in addition to arrays. Mixed or
            -- non-positive integer keys are handled here instead of being
            -- mistaken for a pure positional array. Boolean values are also
            -- normalized as set membership, matching set-style collections.
            for _, key in ipairs(sorted_keys(value)) do
                if key ~= nil and key ~= false and key ~= true then
                    local item = value[key]
                    if item == true and key ~= true then
                        visit(key)
                    elseif item ~= nil and item ~= false then
                        visit(item)
                    end
                end
            end
        end

        -- Keep the visited marker in place. This avoids reprocessing the same
        -- collection when it appears in multiple branches and also prevents
        -- infinite recursion for cyclic collections.
    end

    local top_set_style = true
    for _, item in pairs(values) do
        if item ~= true and item ~= false and item ~= nil then
            top_set_style = false
            break
        end
    end

    -- A top-level wrapper containing only boolean or nil entries with positive
    -- integer keys is a varargs wrapper, not a set. Boolean-valued maps with
    -- other keys are legitimate sets and are visited below.
    if is_varargs_wrapper(values) then
        return result
    end

    local top_indices = collect_indices(values)
    local top_key_count = 0
    for _ in pairs(values) do
        top_key_count = top_key_count + 1
    end

    if (not top_set_style) and has_contiguous_indices(top_indices) and #top_indices == top_key_count then
        for i = 1, #top_indices do
            local item = values[top_indices[i]]
            if item ~= nil and item ~= true and item ~= false then
                visit(item)
            end
        end
    else
        -- Allow a bare collection to be passed without an outer wrapper.
        if next(values) ~= nil and not visited[values] then
            visit(values)
        end
    end

    return result
end

local function first_present(options, keys)
    for i = 1, #keys do
        local value = options[keys[i]]
        if value ~= nil and value ~= false and value ~= true then
            return value
        end
    end
    return nil
end

local function has_any(options, keys)
    for i = 1, #keys do
        if options[keys[i]] ~= nil then
            return true
        end
    end
    return false
end

local function apply_options(builder, options)
    if type(options) ~= "table" then
        return builder
    end

    -- Task and scheduler objects are data objects, not option containers.
    if is_task(options) or type(options.add_task) == "function" then
        return builder
    end

    local callback_keys = { "callback", "run", "action", "job", "work", "fn", "func", "handler", "task", "execute", "invoke", "perform", "call" }
    if has_any(options, callback_keys) then
        local callback_value = first_present(options, callback_keys)
        if callback_value == nil or type(callback_value) == "function" then
            builder:run(callback_value)
        end
    end

    local delay_keys = { "delay", "after", "delay_for", "wait_for", "start_in", "with_delay", "delayFor", "waitFor", "startIn", "withDelay" }
    if has_any(options, delay_keys) then
        builder:after(first_present(options, delay_keys))
    end

    local time_keys = { "run_at", "at_time", "time", "schedule_at", "at", "start_at", "delay_until", "schedule_at_time", "run_at_time", "schedule_for", "at_timestamp", "wait_until", "runAt", "atTime", "scheduleAt", "startAt", "delayUntil", "scheduleAtTime", "runAtTime", "scheduleFor", "atTimestamp", "waitUntil" }
    if has_any(options, time_keys) then
        builder:at_time(first_present(options, time_keys))
    end

    local interval_keys = { "interval", "every", "recurring", "repeat_every", "with_interval", "repeatEvery", "withInterval" }
    if has_any(options, interval_keys) then
        builder:every(first_present(options, interval_keys))
    end

    local priority_keys = { "priority", "prio", "with_priority", "withPriority" }
    if has_any(options, priority_keys) then
        builder:priority(first_present(options, priority_keys))
    end

    local args_keys = { "args", "arguments", "params", "with_args", "withArgs" }
    if has_any(options, args_keys) then
        builder:with_args(first_present(options, args_keys))
    end

    local tag_keys = { "tag", "with_tag", "tagged", "named", "withTag" }
    if has_any(options, tag_keys) then
        builder:tag(first_present(options, tag_keys))
    end

    local timeout_keys = { "timeout", "ttl", "with_timeout", "expires_after", "withTimeout", "expiresAfter" }
    if has_any(options, timeout_keys) then
        builder:timeout(first_present(options, timeout_keys))
    end

    local on_complete_keys = { "on_complete", "onComplete" }
    if has_any(options, on_complete_keys) then
        local on_complete_value = first_present(options, on_complete_keys)
        if on_complete_value == nil or type(on_complete_value) == "function" then
            builder:on_complete(on_complete_value)
        end
    end

    local weight_keys = { "weight", "cost", "with_weight", "withWeight" }
    if has_any(options, weight_keys) then
        builder:weight(first_present(options, weight_keys))
    end

    local dependency_keys = { "dependencies", "depends_on", "depends", "dependsOn", "requires", "needs", "with_dependencies", "withDependencies", "dependency", "depend", "required", "require", "prerequisite", "prerequisites", "withDependency", "dependOn" }
    if has_any(options, dependency_keys) then
        builder:depends_on(first_present(options, dependency_keys))
    end

    local group_keys = { "groups", "group", "with_group", "with_groups", "in_group", "inGroup", "grouped", "withGroup", "withGroups", "group_name", "group_names", "groupName", "groupNames" }
    if has_any(options, group_keys) then
        builder:group(first_present(options, group_keys))
    end

    return builder
end

local constructor_scheduler_keys = { "scheduler", "sched", "queue", "engine", "runner", "task_scheduler", "taskScheduler", "instance", "target", "context", "scheduler_instance", "schedulerInstance" }
local constructor_callback_keys = { "callback", "run", "action", "job", "work", "fn", "func", "handler", "task", "execute", "invoke", "perform", "call" }

local function find_constructor_scheduler(value, visited)
    if is_task(value) then
        return nil
    end

    if type(value) == "table" and type(value.add_task) == "function" then
        return value
    end

    if type(value) ~= "table" then
        return nil
    end

    if visited[value] then
        return nil
    end
    visited[value] = true

    for i = 1, #constructor_scheduler_keys do
        local candidate = value[constructor_scheduler_keys[i]]
        if not is_task(candidate) and type(candidate) == "table" and type(candidate.add_task) == "function" then
            return candidate
        end
    end

    for key, candidate in pairs(value) do
        if type(key) == "string" and not is_task(candidate) and type(candidate) == "table" and type(candidate.add_task) == "function" then
            return candidate
        end
    end

    for key, candidate in pairs(value) do
        if type(key) == "number" and not is_task(candidate) then
            local found = find_constructor_scheduler(candidate, visited)
            if found ~= nil then
                return found
            end
        end
    end

    return nil
end

local function find_constructor_callback(value, visited)
    if is_task(value) then
        return nil
    end

    if type(value) == "function" then
        return value
    end

    if type(value) ~= "table" or type(value.add_task) == "function" then
        return nil
    end

    if visited[value] then
        return nil
    end
    visited[value] = true

    for i = 1, #constructor_callback_keys do
        local candidate = value[constructor_callback_keys[i]]
        if not is_task(candidate) and type(candidate) == "function" then
            return candidate
        end
    end

    for key, candidate in pairs(value) do
        if type(key) == "number" and not is_task(candidate) then
            local found = find_constructor_callback(candidate, visited)
            if found ~= nil then
                return found
            end
        end
    end

    return nil
end

local function extract_constructor_parts(options)
    if type(options) ~= "table" then
        return nil, nil
    end

    return find_constructor_scheduler(options, {}), find_constructor_callback(options, {})
end

function TaskBuilder.new(...)
    local argc = select("#", ...)
    local scheduler = nil
    local callback = nil
    local option_tables = {}

    for i = 1, argc do
        local arg = select(i, ...)
        if type(arg) == "table" and type(arg.add_task) == "function" then
            if scheduler == nil then
                scheduler = arg
            end
        elseif type(arg) == "function" then
            if callback == nil then
                callback = arg
            end
        elseif type(arg) == "table" and not is_task(arg) then
            option_tables[#option_tables + 1] = arg
        end
    end

    if scheduler == nil then
        for i = 1, #option_tables do
            local found_scheduler, found_callback = extract_constructor_parts(option_tables[i])
            if found_scheduler ~= nil then
                scheduler = found_scheduler
                if callback == nil then
                    callback = found_callback
                end
                break
            end
        end
    end

    if callback == nil then
        for i = 1, #option_tables do
            local _, found_callback = extract_constructor_parts(option_tables[i])
            if found_callback ~= nil then
                callback = found_callback
                break
            end
        end
    end

    if type(scheduler) ~= "table" or type(scheduler.add_task) ~= "function" then
        error("TaskBuilder.new requires a scheduler instance")
    end

    local builder = setmetatable({
        _scheduler = scheduler,
        _callback = (type(callback) == "function") and callback or nil,
        _delay = 0,
        _run_at = nil,
        _interval = nil,
        _priority = 0,
        _args = nil,
        _tag = nil,
        _timeout = nil,
        _on_complete = nil,
        _weight = nil,
        _dependencies = {},
        _groups = {},
    }, TaskBuilder)

    for i = 1, #option_tables do
        local opts = option_tables[i]
        if type(opts) == "table" then
            apply_options(builder, opts)
            local option_indices = {}
            for key in pairs(opts) do
                if type(key) == "number" and key > 0 and key == math.floor(key) then
                    option_indices[#option_indices + 1] = key
                end
            end
            table.sort(option_indices)
            for _, j in ipairs(option_indices) do
                local item = opts[j]
                if type(item) == "table" and type(item.add_task) ~= "function" and not is_task(item) and item ~= scheduler and item ~= callback then
                    apply_options(builder, item)
                end
            end
        end
    end

    return builder
end

function TaskBuilder:run(callback)
    if type(callback) ~= "function" then
        callback = nil
    end
    self._callback = callback
    return self
end

function TaskBuilder:after(delay)
    if delay == nil or delay == false or delay == true then
        delay = 0
    end
    self._delay = delay
    self._run_at = nil
    return self
end

function TaskBuilder:at_time(time)
    if time == false or time == true then
        time = nil
    end
    self._run_at = time
    if time ~= nil then
        self._delay = 0
    end
    return self
end

function TaskBuilder:every(interval)
    if interval == false or interval == true then
        interval = nil
    end
    self._interval = interval
    return self
end

function TaskBuilder:priority(priority)
    if priority == nil or priority == false or priority == true then
        priority = 0
    end
    self._priority = priority
    return self
end

function TaskBuilder:with_args(args)
    if args == false or args == true then
        args = nil
    end
    self._args = args
    return self
end

function TaskBuilder:tag(tag)
    if tag == false or tag == true then
        tag = nil
    end
    self._tag = tag
    return self
end

function TaskBuilder:timeout(timeout)
    if timeout == false or timeout == true then
        timeout = nil
    end
    self._timeout = timeout
    return self
end

function TaskBuilder:on_complete(callback)
    if type(callback) ~= "function" then
        callback = nil
    end
    self._on_complete = callback
    return self
end

function TaskBuilder:weight(weight)
    if weight == false or weight == true then
        weight = nil
    end
    self._weight = weight
    return self
end

function TaskBuilder:depends_on(dependency, ...)
    local function add_dependency(value)
        if value == nil or value == true or value == false then
            return
        end

        local dependencies = collect_values(value)
        for i = 1, #dependencies do
            if not is_task(dependencies[i]) then
                error("TaskBuilder:depends_on expects task objects")
            end
            append_unique(self._dependencies, dependencies[i])
        end
    end

    add_dependency(dependency)
    for i = 1, select("#", ...) do
        add_dependency(select(i, ...))
    end
    return self
end

function TaskBuilder:group(name, ...)
    local function add_group(value)
        if value == nil or value == true or value == false then
            return
        end

        local groups = collect_values(value)
        for i = 1, #groups do
            append_unique(self._groups, groups[i])
        end
    end

    add_group(name)
    for i = 1, select("#", ...) do
        add_group(select(i, ...))
    end
    return self
end

function TaskBuilder:options(options)
    return apply_options(self, options)
end

function TaskBuilder:schedule()
    if type(self._callback) ~= "function" then
        error("TaskBuilder: a callback is required; call :run(callback) first")
    end

    local delay = self._delay
    if self._run_at ~= nil then
        delay = self._run_at - self._scheduler:get_time()
        if delay < 0 then
            delay = 0
        end
    end
    self._run_at = nil

    local task = self._scheduler:add_task(
        self._callback,
        delay,
        self._interval,
        self._priority,
        self._args,
        self._tag,
        self._timeout,
        self._on_complete,
        self._weight
    )

    for i = 1, #self._dependencies do
        if type(self._scheduler.add_dependency) ~= "function" then
            error("TaskBuilder: scheduler does not support dependencies")
        end
        self._scheduler:add_dependency(task, self._dependencies[i])
    end

    for i = 1, #self._groups do
        if type(self._scheduler.add_task_to_group) ~= "function" then
            error("TaskBuilder: scheduler does not support task groups")
        end
        self._scheduler:add_task_to_group(task, self._groups[i])
    end

    return task
end

function TaskBuilder:schedule_at(time)
    if time == false or time == true then
        time = nil
    end
    self._run_at = time
    if time ~= nil then
        self._delay = 0
    end
    return self:schedule()
end

function TaskBuilder:now()
    self._delay = 0
    self._run_at = nil
    return self:schedule()
end

local aliases = {
    callback = "run",
    action = "run",
    job = "run",
    work = "run",
    fn = "run",
    func = "run",
    handler = "run",
    task = "run",
    execute = "run",
    invoke = "run",
    perform = "run",
    call = "run",
    delay = "after",
    with_delay = "after",
    delay_for = "after",
    wait_for = "after",
    start_in = "after",
    wait = "after",
    withDelay = "after",
    delayFor = "after",
    waitFor = "after",
    startIn = "after",
    at = "at_time",
    run_at = "at_time",
    start_at = "at_time",
    delay_until = "at_time",
    schedule_at_time = "schedule_at",
    run_at_time = "schedule_at",
    schedule_for = "schedule_at",
    at_timestamp = "at_time",
    wait_until = "at_time",
    runAt = "at_time",
    atTime = "at_time",
    startAt = "at_time",
    delayUntil = "at_time",
    scheduleAtTime = "schedule_at",
    runAtTime = "schedule_at",
    scheduleFor = "schedule_at",
    atTimestamp = "at_time",
    waitUntil = "at_time",
    scheduleAt = "schedule_at",
    interval = "every",
    recurring = "every",
    repeat_every = "every",
    with_interval = "every",
    repeatEvery = "every",
    withInterval = "every",
    with_priority = "priority",
    prio = "priority",
    withPriority = "priority",
    args = "with_args",
    arguments = "with_args",
    params = "with_args",
    with_args = "with_args",
    withArgs = "with_args",
    with_tag = "tag",
    tagged = "tag",
    named = "tag",
    withTag = "tag",
    with_timeout = "timeout",
    expires_after = "timeout",
    ttl = "timeout",
    withTimeout = "timeout",
    expiresAfter = "timeout",
    onComplete = "on_complete",
    with_weight = "weight",
    cost = "weight",
    withWeight = "weight",
    depends = "depends_on",
    dependsOn = "depends_on",
    requires = "depends_on",
    needs = "depends_on",
    with_dependencies = "depends_on",
    dependencies = "depends_on",
    withDependencies = "depends_on",
    withDependency = "depends_on",
    in_group = "group",
    inGroup = "group",
    with_group = "group",
    withGroup = "group",
    with_groups = "group",
    groups = "group",
    grouped = "group",
    withGroups = "group",
    groupName = "group",
    groupNames = "group",
    immediately = "now",
    asap = "now",
    right_now = "now",
    build = "schedule",
    submit = "schedule",
    enqueue = "schedule",
    create = "schedule",
    add = "schedule",
    register = "schedule",
    push = "schedule",
    configure = "options",
    with_options = "options",
    set_options = "options",
    options = "options",
    config = "options",
    settings = "options",
    opts = "options",
}

for alias, canonical in pairs(aliases) do
    if TaskBuilder[alias] == nil then
        TaskBuilder[alias] = function(self, ...)
            return self[canonical](self, ...)
        end
    end
end

return TaskBuilder
