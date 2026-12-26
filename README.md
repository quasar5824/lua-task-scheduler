# Lua Task Scheduler

A simple, efficient priority-based task scheduler for Lua. It supports one-time delayed tasks and recurring intervals.

## Usage

```lua
local Scheduler = require("scheduler")
local sched = Scheduler.new()

-- Add a task to run after 2 seconds
sched:add_task(function(currentTime, task, args)
    print("Hello " .. args.name .. " at " .. currentTime)
end, 2, nil, 0, {name = "World"})

-- Add a recurring task every 1 second
sched:add_task(function(currentTime)
    print("Tick at " .. currentTime)
end, 0, 1)

-- In your main loop
while true do
    local dt = 0.1 -- simulated delta time
    sched:update(dt)
    -- sleep or wait
end
```

## API

- `new()`: Creates a new scheduler instance.
- `add_task(callback, delay, interval, priority, args, tag, timeout, on_complete, weight)`: Schedules a task.
- `cancel_task(task)`: Marks a task as cancelled.
- `cancel_tasks_by_tag(tag)`: Marks all tasks with the given tag as cancelled.
- `remove_task(task)`: Immediately removes a task from the queue.
- `remove_tasks_by_tag(tag)`: Immediately removes all tasks with the given tag.
- `reschedule_task(task, new_delay)`: Changes the execution time of a task.
- `update_task(task, updates)`: Updates task properties (delay, priority, etc.).
- `update(deltaTime, maxExecutionTime, maxTasks)`: Advances clock and executes due tasks. `maxExecutionTime` limits execution budget and `maxTasks` limits the number of tasks executed.
- `execute_due(maxExecutionTime)`: Manually triggers execution of due tasks.
- `prune_cancelled()`: Removes cancelled tasks from the internal list.
- `clear()`: Removes all tasks and resets task IDs.
- `pending_tasks()`: Returns count of non-cancelled tasks.
- `total_tasks()`: Returns total count of tasks in the queue.
- `get_tasks()`: Returns a list of all current task objects.
- `get_active_tasks()`: Returns a list of non-cancelled tasks.
- `get_tasks_by_tag(tag)`: Returns tasks filtered by tag.
- `get_task_by_id(id)`: Returns a task by its unique ID.
- `peek_next_task()`: Returns the next non-cancelled task to run.
- `pause()`: Suspends the execution of tasks.
- `resume()`: Resumes the execution of tasks.
- `is_paused()`: Returns whether the scheduler is currently paused.
- `get_time()`: Returns the current scheduler time.
- `set_time(time)`: Sets the current scheduler time.

## Fluent Task Builder

The optional `task_builder` module provides a fluent interface for scheduling tasks.

```lua
local Scheduler = require("scheduler")
local TaskBuilder = require("task_builder")

local sched = Scheduler.new()
local task = TaskBuilder.new(sched)
    :run(function(currentTime, task, args)
        print("Hello " .. args.name)
    end)
    :after(2)
    :every(1)
    :priority(5)
    :with_args({name = "World"})
    :tag("worker")
    :timeout(10)
    :on_complete(function(currentTime, task, result)
        print("Completed: " .. tostring(result))
    end)
    :weight(3)
    :depends_on(other_task)
    :group("workers")
    :schedule()

-- Schedule a task to run immediately
TaskBuilder.new(sched):run(function() print("now") end):now()

-- Schedule a task at an absolute scheduler time
TaskBuilder.new(sched):run(function() print("later") end):schedule_at(25)
```

Additional builder conveniences:

- `:at_time(time)` / `:schedule_at(time)`: Schedule using an absolute scheduler time.
- `:depends_on(task, ...)` and `:group(name, ...)`: Accept multiple values as well as lists.
- Common aliases such as `:delay()`, `:with_delay()`, `:run_at()`, `:start_at()`, `:with_interval()`, `:with_dependencies()`, `:with_groups()`, and `:immediately()`.
- Dependencies and groups may also be provided as nested arrays or maps when constructing a builder.
- `TaskBuilder.new` accepts an options table in place of, or in addition to, the callback for constructor flexibility.
- `TaskBuilder.new` may also receive a scheduler or callback as a positional element of that options table.

Collection handling:

- Arrays collect their values.
- Maps collect their values, or their keys when the corresponding value is `true`.
- Nested arrays and maps are flattened.
- `nil`, `false`, and `true` entries are ignored.
- Contiguous boolean-only tables are treated as varargs wrappers rather than collections.

## Testing

Run the smoke tests:

```sh
lua smoke_test.lua
```

Run the full test suite:

```sh
lua test_scheduler.lua
```

Run the task builder tests:

```sh
lua test_task_builder.lua
```
