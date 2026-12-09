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

type PackingItemResponse = {
  id: string;
  scope: "personal" | "shared";
  name: string;
  assigneeId: string | null;
  isPacked: boolean;
  createdBy: string | null;
};

const setup = async () => {
  const kuba = await createUser("Kuba");
  const ola = await createUser("Ola");
  const { id } = await createTrip(kuba);
  await db.insert(tripMember).values({ tripId: id, userId: ola.id, role: "participant" });
  return { kuba, ola, id };
};

const addItem = async (
  as: TestUser,
  tripId: string,
  body: unknown = { scope: "shared", name: "Głośnik" },
) => {
  const response = await request(`/trips/${tripId}/packing`, as, { method: "POST", body });
  return (await response.json()) as PackingItemResponse;
};

const updateItem = (as: TestUser, tripId: string, itemId: string, body: unknown) =>
  request(`/trips/${tripId}/packing/${itemId}`, as, { method: "PATCH", body });

const getItems = async (as: TestUser, tripId: string) => {
  const response = await request(`/trips/${tripId}/packing`, as);
  return (await response.json()) as PackingItemResponse[];
};

describe("packing access", () => {
  test("requires authentication", async () => {
    const { id } = await setup();
    const response = await app.request(`/trips/${id}/packing`);
    expect(response.status).toBe(401);
  });

  test("hides the list from non-members", async () => {
    const { kuba, id } = await setup();
    const item = await addItem(kuba, id);
    const stranger = await createUser("Zuza");

    const responses = await Promise.all([
      request(`/trips/${id}/packing`, stranger),
      request(`/trips/${id}/packing`, stranger, {
        method: "POST",
        body: { scope: "shared", name: "Apteczka" },
      }),
      updateItem(stranger, id, item.id, { isPacked: true }),
      request(`/trips/${id}/packing/${item.id}`, stranger, { method: "DELETE" }),
    ]);

    expect(responses.map((response) => response.status)).toEqual([404, 404, 404, 404]);
  });

  test("does not reach items of another trip", async () => {
    const { kuba, id } = await setup();
    const item = await addItem(kuba, id);
    const { id: otherTripId } = await createTrip(kuba);

    const response = await updateItem(kuba, otherTripId, item.id, { isPacked: true });

    expect(response.status).toBe(404);
    expect(await response.json()).toMatchObject({ error: { code: "packing_item_not_found" } });
  });
});

describe("personal and shared lists", () => {
  test("shows shared items to everyone and personal items only to their owner", async () => {
    const { kuba, ola, id } = await setup();
    await addItem(kuba, id, { scope: "shared", name: "Głośnik" });
    await addItem(kuba, id, { scope: "personal", name: "Dowód Kuby" });
    await addItem(ola, id, { scope: "personal", name: "Dowód Oli" });

    const kubaItems = await getItems(kuba, id);
    const olaItems = await getItems(ola, id);

    expect(kubaItems.map((item) => [item.name, item.scope])).toEqual([
      ["Głośnik", "shared"],
      ["Dowód Kuby", "personal"],
    ]);
    expect(olaItems.map((item) => [item.name, item.scope])).toEqual([
      ["Głośnik", "shared"],
      ["Dowód Oli", "personal"],
    ]);
  });

  test("keeps other members away from a personal item", async () => {
    const { kuba, ola, id } = await setup();
    const item = await addItem(kuba, id, { scope: "personal", name: "Dowód" });

    const responses = await Promise.all([
      updateItem(ola, id, item.id, { isPacked: true }),
      request(`/trips/${id}/packing/${item.id}`, ola, { method: "DELETE" }),
    ]);

    expect(responses.map((response) => response.status)).toEqual([404, 404]);
    expect(await getItems(kuba, id)).toMatchObject([{ id: item.id, isPacked: false }]);
  });

  test("lets any member change a shared item", async () => {
    const { kuba, ola, id } = await setup();
    const item = await addItem(kuba, id);

    const response = await updateItem(ola, id, item.id, { isPacked: true });

    expect(response.status).toBe(200);
    expect(await response.json()).toMatchObject({ isPacked: true });
  });
});

describe("adding items", () => {
  test("creates an unpacked item authored by the member", async () => {
    const { kuba, ola, id } = await setup();
    const response = await request(`/trips/${id}/packing`, ola, {
      method: "POST",
      body: { scope: "shared", name: "  Apteczka  ", assigneeId: kuba.id },
    });

    expect(response.status).toBe(201);
    expect(await response.json()).toMatchObject({
      scope: "shared",
      name: "Apteczka",
      assigneeId: kuba.id,
      isPacked: false,
      createdBy: ola.id,
    });
  });

  test("leaves the assignee empty by default", async () => {
    const { kuba, id } = await setup();
    const item = await addItem(kuba, id);

    expect(item.assigneeId).toBeNull();
  });

  test("rejects an assignee on a personal item", async () => {
    const { kuba, id } = await setup();

    const response = await request(`/trips/${id}/packing`, kuba, {
      method: "POST",
      body: { scope: "personal", name: "Dowód", assigneeId: kuba.id },
    });

    expect(response.status).toBe(400);
    expect(await response.json()).toMatchObject({ error: { code: "validation_error" } });
  });

  test("rejects an assignee outside the trip", async () => {
    const { kuba, id } = await setup();
    const stranger = await createUser("Zuza");

    const response = await request(`/trips/${id}/packing`, kuba, {
      method: "POST",
      body: { scope: "shared", name: "Głośnik", assigneeId: stranger.id },
    });

    expect(response.status).toBe(400);
    expect(await response.json()).toMatchObject({ error: { code: "invalid_assignee" } });
  });

  test("validates the scope and name", async () => {
    const { kuba, id } = await setup();
    const invalidBodies = [
      { name: "Głośnik" },
      { scope: "group", name: "Głośnik" },
      { scope: "shared", name: "   " },
      { scope: "shared", name: "x".repeat(81) },
    ];

    const responses = await Promise.all(
      invalidBodies.map((body) => request(`/trips/${id}/packing`, kuba, { method: "POST", body })),
    );

    expect(responses.map((response) => response.status)).toEqual([400, 400, 400, 400]);
  });
});

describe("updating items", () => {
  test("packs and unpacks an item", async () => {
    const { kuba, id } = await setup();
    const item = await addItem(kuba, id);

    const packed = await updateItem(kuba, id, item.id, { isPacked: true });
    expect(await packed.json()).toMatchObject({ isPacked: true });

    const unpacked = await updateItem(kuba, id, item.id, { isPacked: false });
    expect(await unpacked.json()).toMatchObject({ isPacked: false });
  });

  test("renames an item and keeps the other fields", async () => {
    const { kuba, ola, id } = await setup();
    const item = await addItem(kuba, id, { scope: "shared", name: "Głośnik", assigneeId: ola.id });

    const response = await updateItem(kuba, id, item.id, { name: "Głośnik JBL" });

    expect(await response.json()).toMatchObject({
      name: "Głośnik JBL",
      assigneeId: ola.id,
      isPacked: false,
    });
  });

  test("assigns and unassigns a shared item", async () => {
    const { kuba, ola, id } = await setup();
    const item = await addItem(kuba, id);

    const assigned = await updateItem(kuba, id, item.id, { assigneeId: ola.id });
    expect(await assigned.json()).toMatchObject({ assigneeId: ola.id });

    const unassigned = await updateItem(kuba, id, item.id, { assigneeId: null });
    expect(await unassigned.json()).toMatchObject({ assigneeId: null });
  });

  test("rejects assigning a personal item", async () => {
    const { kuba, id } = await setup();
    const item = await addItem(kuba, id, { scope: "personal", name: "Dowód" });

    const response = await updateItem(kuba, id, item.id, { assigneeId: kuba.id });

    expect(response.status).toBe(400);
    expect(await response.json()).toMatchObject({ error: { code: "personal_item_unassignable" } });
  });

  test("allows clearing the assignee of a personal item", async () => {
    const { kuba, id } = await setup();
    const item = await addItem(kuba, id, { scope: "personal", name: "Dowód" });

    const response = await updateItem(kuba, id, item.id, { assigneeId: null });

    expect(response.status).toBe(200);
  });

  test("rejects assigning someone outside the trip", async () => {
    const { kuba, id } = await setup();
    const item = await addItem(kuba, id);
    const stranger = await createUser("Zuza");

    const response = await updateItem(kuba, id, item.id, { assigneeId: stranger.id });

    expect(response.status).toBe(400);
    expect(await response.json()).toMatchObject({ error: { code: "invalid_assignee" } });
  });

  test("rejects an empty update", async () => {
    const { kuba, id } = await setup();
    const item = await addItem(kuba, id);

    const response = await updateItem(kuba, id, item.id, {});

    expect(response.status).toBe(400);
    expect(await response.json()).toMatchObject({ error: { code: "validation_error" } });
  });
});

describe("deleting items", () => {
  test("deletes an item", async () => {
    const { kuba, ola, id } = await setup();
    const item = await addItem(kuba, id);

    const response = await request(`/trips/${id}/packing/${item.id}`, ola, { method: "DELETE" });

    expect(response.status).toBe(204);
    expect(await getItems(kuba, id)).toEqual([]);
  });

  test("reports a missing item", async () => {
    const { kuba, id } = await setup();

    const response = await request(`/trips/${id}/packing/${crypto.randomUUID()}`, kuba, {
      method: "DELETE",
    });

    expect(response.status).toBe(404);
    expect(await response.json()).toMatchObject({ error: { code: "packing_item_not_found" } });
  });
});
