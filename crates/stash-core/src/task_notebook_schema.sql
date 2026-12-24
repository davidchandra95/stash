-- A project task inherits its notebook. A direct assignment has no project.
-- As with projects, a referenced notebook may arrive after the task.
ALTER TABLE tasks ADD COLUMN notebook_id TEXT CHECK (notebook_id IS NULL OR project_id IS NULL);
PRAGMA user_version=24;
