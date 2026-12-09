import { beforeAll, beforeEach, describe, expect, test } from "bun:test";
import { db } from "../db";
import { trip, tripMember, user } from "../db/schema";
import app from "../index";
import { createTrip, createUser, request, type TestUser } from "./test-helpers";

beforeAll(() => {
  if (!process.env.DATABASE_URL?.endsWith("_test")) {
    throw new Error("Tests must run against the test database, run `bun run test`");
  }
});

beforeEach(async () => {
  await db.delete(trip);
  await db.delete(user);
});

type TaskResponse = {
  id: string;
  title: string;
  assigneeId: string | null;
  dueDate: string | null;
  isDone: boolean;
  completedAt: string | null;
  createdBy: string | null;
};

const setup = async () => {
  const kuba = await createUser("Kuba");
  const ola = await createUser("Ola");
  const { id } = await createTrip(kuba);
  await db.insert(tripMember).values({ tripId: id, userId: ola.id, role: "participant" });
  return { kuba, ola, id };
};

const addTask = async (as: TestUser, tripId: string, body: unknown = { title: "Kupić bilety" }) => {
  const response = await request(`/trips/${tripId}/tasks`, as, { method: "POST", body });
  return (await response.json()) as TaskResponse;
};

const updateTask = (as: TestUser, tripId: string, taskId: string, body: unknown) =>
  request(`/trips/${tripId}/tasks/${taskId}`, as, { method: "PATCH", body });

const getTasks = async (as: TestUser, tripId: string) => {
  const response = await request(`/trips/${tripId}/tasks`, as);
  return (await response.json()) as TaskResponse[];
};

describe("task access", () => {
  test("requires authentication", async () => {
    const { id } = await setup();
    const response = await app.request(`/trips/${id}/tasks`);
    expect(response.status).toBe(401);
  });

  test("hides tasks from non-members", async () => {
    const { kuba, id } = await setup();
    const task = await addTask(kuba, id);
    const stranger = await createUser("Zuza");

    const responses = await Promise.all([
      request(`/trips/${id}/tasks`, stranger),
      request(`/trips/${id}/tasks`, stranger, { method: "POST", body: { title: "Nocleg" } }),
      updateTask(stranger, id, task.id, { isDone: true }),
      request(`/trips/${id}/tasks/${task.id}`, stranger, { method: "DELETE" }),
    ]);

    expect(responses.map((response) => response.status)).toEqual([404, 404, 404, 404]);
  });

  test("does not reach tasks of another trip", async () => {
    const { kuba, id } = await setup();
    const task = await addTask(kuba, id);
    const { id: otherTripId } = await createTrip(kuba);

    const response = await updateTask(kuba, otherTripId, task.id, { isDone: true });

    expect(response.status).toBe(404);
    expect(await response.json()).toMatchObject({ error: { code: "task_not_found" } });
  });
});

describe("creating tasks", () => {
  test("creates an open task authored by the member", async () => {
    const { kuba, ola, id } = await setup();
    const response = await request(`/trips/${id}/tasks`, ola, {
      method: "POST",
      body: { title: "  Kupić bilety  ", assigneeId: kuba.id, dueDate: "2027-05-01" },
    });

    expect(response.status).toBe(201);
    expect(await response.json()).toMatchObject({
      title: "Kupić bilety",
      assigneeId: kuba.id,
      dueDate: "2027-05-01",
      isDone: false,
      completedAt: null,
      createdBy: ola.id,
    });
  });

  test("leaves the assignee and due date empty by default", async () => {
    const { kuba, id } = await setup();
    const task = await addTask(kuba, id);

    expect(task).toMatchObject({ assigneeId: null, dueDate: null });
  });

  test("rejects an assignee outside the trip", async () => {
    const { kuba, id } = await setup();
    const stranger = await createUser("Zuza");

    const response = await request(`/trips/${id}/tasks`, kuba, {
      method: "POST",
      body: { title: "Kupić bilety", assigneeId: stranger.id },
    });

    expect(response.status).toBe(400);
    expect(await response.json()).toMatchObject({ error: { code: "invalid_assignee" } });
  });

  test("validates the title and due date", async () => {
    const { kuba, id } = await setup();
    const invalidBodies = [
      {},
      { title: "   " },
      { title: "x".repeat(121) },
      { title: "Kupić bilety", dueDate: "jutro" },
    ];

    const responses = await Promise.all(
      invalidBodies.map((body) => request(`/trips/${id}/tasks`, kuba, { method: "POST", body })),
    );

    expect(responses.map((response) => response.status)).toEqual([400, 400, 400, 400]);
  });
});

describe("listing tasks", () => {
  test("lists tasks by due date with undated ones last", async () => {
    const { kuba, id } = await setup();
    await addTask(kuba, id, { title: "Bez terminu" });
    await addTask(kuba, id, { title: "Później", dueDate: "2027-05-10" });
    await addTask(kuba, id, { title: "Wcześniej", dueDate: "2027-04-01" });

    const tasks = await getTasks(kuba, id);

    expect(tasks.map((task) => task.title)).toEqual(["Wcześniej", "Później", "Bez terminu"]);
  });

  test("keeps tasks with the same due date in creation order", async () => {
    const { kuba, id } = await setup();
    await addTask(kuba, id, { title: "Pierwsze" });
    await addTask(kuba, id, { title: "Drugie" });

    const tasks = await getTasks(kuba, id);

    expect(tasks.map((task) => task.title)).toEqual(["Pierwsze", "Drugie"]);
  });
});

describe("updating tasks", () => {
  test("completes and reopens a task", async () => {
    const { kuba, ola, id } = await setup();
    const task = await addTask(kuba, id);

    const completed = (await (
      await updateTask(ola, id, task.id, { isDone: true })
    ).json()) as TaskResponse;
    expect(completed.isDone).toBe(true);
    expect(completed.completedAt).not.toBeNull();

    const reopened = (await (
      await updateTask(ola, id, task.id, { isDone: false })
    ).json()) as TaskResponse;
    expect(reopened).toMatchObject({ isDone: false, completedAt: null });
  });

  test("keeps the completion time when completing a task again", async () => {
    const { kuba, id } = await setup();
    const task = await addTask(kuba, id);

    const first = (await (
      await updateTask(kuba, id, task.id, { isDone: true })
    ).json()) as TaskResponse;
    const second = (await (
      await updateTask(kuba, id, task.id, { isDone: true })
    ).json()) as TaskResponse;

    expect(second.completedAt).toBe(first.completedAt);
  });

  test("changes only the fields that are sent", async () => {
    const { kuba, ola, id } = await setup();
    const task = await addTask(kuba, id, {
      title: "Kupić bilety",
      assigneeId: ola.id,
      dueDate: "2027-05-01",
    });

    const response = await updateTask(kuba, id, task.id, { title: "Kupić bilety na pociąg" });

    expect(response.status).toBe(200);
    expect(await response.json()).toMatchObject({
      title: "Kupić bilety na pociąg",
      assigneeId: ola.id,
      dueDate: "2027-05-01",
      isDone: false,
    });
  });

  test("clears the assignee and due date with null", async () => {
    const { kuba, ola, id } = await setup();
    const task = await addTask(kuba, id, {
      title: "Kupić bilety",
      assigneeId: ola.id,
      dueDate: "2027-05-01",
    });

    const response = await updateTask(kuba, id, task.id, { assigneeId: null, dueDate: null });

    expect(await response.json()).toMatchObject({ assigneeId: null, dueDate: null });
  });

  test("rejects reassigning to someone outside the trip", async () => {
    const { kuba, id } = await setup();
    const task = await addTask(kuba, id);
    const stranger = await createUser("Zuza");

    const response = await updateTask(kuba, id, task.id, { assigneeId: stranger.id });

    expect(response.status).toBe(400);
    expect(await response.json()).toMatchObject({ error: { code: "invalid_assignee" } });
  });

  test("rejects an empty update", async () => {
    const { kuba, id } = await setup();
    const task = await addTask(kuba, id);

    const response = await updateTask(kuba, id, task.id, {});

    expect(response.status).toBe(400);
    expect(await response.json()).toMatchObject({ error: { code: "validation_error" } });
  });
});

describe("deleting tasks", () => {
  test("deletes a task", async () => {
    const { kuba, ola, id } = await setup();
    const task = await addTask(kuba, id);

    const response = await request(`/trips/${id}/tasks/${task.id}`, ola, { method: "DELETE" });

    expect(response.status).toBe(204);
    expect(await getTasks(kuba, id)).toEqual([]);
  });

  test("reports a missing task", async () => {
    const { kuba, id } = await setup();

    const response = await request(`/trips/${id}/tasks/${crypto.randomUUID()}`, kuba, {
      method: "DELETE",
    });

    expect(response.status).toBe(404);
    expect(await response.json()).toMatchObject({ error: { code: "task_not_found" } });
  });
});
