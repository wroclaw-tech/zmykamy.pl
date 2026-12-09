import { beforeAll, beforeEach, describe, expect, test } from "bun:test";
import { eq } from "drizzle-orm";
import { db } from "../db";
import { poll, trip, tripMember, user } from "../db/schema";
import app from "../index";
import { getPollStatus } from "../lib/polls";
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

type PollResponse = {
  id: string;
  question: string;
  status: "open" | "closed" | "resolved";
  createdBy: string | null;
  closesAt: string | null;
  winningOptionId: string | null;
  planDate: string | null;
  myOptionId: string | null;
  voterCount: number;
  options: {
    id: string;
    name: string;
    description: string | null;
    voteCount: number;
    voterIds: string[];
  }[];
};

const dinner = {
  question: "Gdzie na kolację?",
  options: [{ name: "Cervejaria Ramiro", description: "Owoce morza" }, { name: "Time Out Market" }],
};

const setup = async () => {
  const kuba = await createUser("Kuba");
  const ola = await createUser("Ola");
  const bartek = await createUser("Bartek");
  const { id } = await createTrip(kuba);
  await db.insert(tripMember).values([
    { tripId: id, userId: ola.id, role: "participant" },
    { tripId: id, userId: bartek.id, role: "participant" },
  ]);
  return { kuba, ola, bartek, id };
};

const createPoll = async (as: TestUser, tripId: string, body: unknown = dinner) => {
  const response = await request(`/trips/${tripId}/polls`, as, { method: "POST", body });
  return (await response.json()) as PollResponse;
};

const vote = (as: TestUser, tripId: string, pollId: string, optionId: string) =>
  request(`/trips/${tripId}/polls/${pollId}/vote`, as, { method: "PUT", body: { optionId } });

const withdrawVote = (as: TestUser, tripId: string, pollId: string) =>
  request(`/trips/${tripId}/polls/${pollId}/vote`, as, { method: "DELETE" });

const resolve = (as: TestUser, tripId: string, pollId: string, body: unknown = {}) =>
  request(`/trips/${tripId}/polls/${pollId}/resolve`, as, { method: "POST", body });

const closePoll = (pollId: string) =>
  db
    .update(poll)
    .set({ closesAt: new Date(Date.now() - 60_000) })
    .where(eq(poll.id, pollId));

const inOneHour = () => new Date(Date.now() + 60 * 60_000).toISOString();

describe("getPollStatus", () => {
  const now = new Date("2027-05-14T12:00:00Z");

  test("is open without a closing time", () => {
    expect(getPollStatus({ resolvedAt: null, closesAt: null }, now)).toBe("open");
  });

  test("is open until the closing time", () => {
    const closesAt = new Date("2027-05-14T13:00:00Z");
    expect(getPollStatus({ resolvedAt: null, closesAt }, now)).toBe("open");
  });

  test("is closed from the closing time on", () => {
    expect(getPollStatus({ resolvedAt: null, closesAt: now }, now)).toBe("closed");
  });

  test("is resolved once resolved, even before the closing time", () => {
    const closesAt = new Date("2027-05-14T13:00:00Z");
    expect(getPollStatus({ resolvedAt: now, closesAt }, now)).toBe("resolved");
  });
});

describe("poll access", () => {
  test("requires authentication", async () => {
    const { id } = await setup();
    const response = await app.request(`/trips/${id}/polls`);
    expect(response.status).toBe(401);
  });

  test("hides polls from non-members", async () => {
    const { kuba, id } = await setup();
    const created = await createPoll(kuba, id);
    const stranger = await createUser("Zuza");
    const [firstOption] = created.options;

    const responses = await Promise.all([
      request(`/trips/${id}/polls`, stranger),
      request(`/trips/${id}/polls`, stranger, { method: "POST", body: dinner }),
      request(`/trips/${id}/polls/${created.id}`, stranger),
      vote(stranger, id, created.id, firstOption?.id ?? ""),
      withdrawVote(stranger, id, created.id),
      resolve(stranger, id, created.id),
      request(`/trips/${id}/polls/${created.id}`, stranger, { method: "DELETE" }),
    ]);

    expect(responses.map((response) => response.status)).toEqual([
      404, 404, 404, 404, 404, 404, 404,
    ]);
  });

  test("does not reach polls of another trip", async () => {
    const { kuba, id } = await setup();
    const created = await createPoll(kuba, id);
    const { id: otherTripId } = await createTrip(kuba);

    const response = await request(`/trips/${otherTripId}/polls/${created.id}`, kuba);

    expect(response.status).toBe(404);
    expect(await response.json()).toMatchObject({ error: { code: "poll_not_found" } });
  });
});

describe("creating polls", () => {
  test("creates an open poll with options in the given order", async () => {
    const { ola, id } = await setup();
    const closesAt = inOneHour();
    const response = await request(`/trips/${id}/polls`, ola, {
      method: "POST",
      body: { ...dinner, closesAt },
    });

    expect(response.status).toBe(201);
    const created = (await response.json()) as PollResponse;
    expect(created).toMatchObject({
      question: "Gdzie na kolację?",
      status: "open",
      createdBy: ola.id,
      winningOptionId: null,
      planDate: null,
      myOptionId: null,
      voterCount: 0,
    });
    expect(new Date(created.closesAt ?? "").toISOString()).toBe(closesAt);
    expect(created.options).toMatchObject([
      { name: "Cervejaria Ramiro", description: "Owoce morza", voteCount: 0, voterIds: [] },
      { name: "Time Out Market", description: null, voteCount: 0, voterIds: [] },
    ]);
  });

  test("validates the question, options and closing time", async () => {
    const { kuba, id } = await setup();
    const option = { name: "Opcja" };
    const invalidBodies = [
      { ...dinner, question: "   " },
      { ...dinner, options: [option] },
      { ...dinner, options: Array.from({ length: 11 }, () => option) },
      { ...dinner, options: [option, { name: "" }] },
      { ...dinner, closesAt: new Date(Date.now() - 60_000).toISOString() },
      { ...dinner, closesAt: "jutro" },
    ];

    const responses = await Promise.all(
      invalidBodies.map((body) => request(`/trips/${id}/polls`, kuba, { method: "POST", body })),
    );

    expect(responses.map((response) => response.status)).toEqual([400, 400, 400, 400, 400, 400]);
  });
});

describe("listing polls", () => {
  test("lists the newest polls first", async () => {
    const { kuba, id } = await setup();
    await createPoll(kuba, id, { ...dinner, question: "Pierwsze" });
    await createPoll(kuba, id, { ...dinner, question: "Drugie" });

    const response = await request(`/trips/${id}/polls`, kuba);
    const list = (await response.json()) as PollResponse[];

    expect(list.map((item) => item.question)).toEqual(["Drugie", "Pierwsze"]);
  });
});

describe("voting", () => {
  test("counts votes and shows each member their own choice", async () => {
    const { kuba, ola, bartek, id } = await setup();
    const created = await createPoll(kuba, id);
    const [ramiro, market] = created.options;
    if (!ramiro || !market) throw new Error("Poll options missing");

    await vote(kuba, id, created.id, ramiro.id);
    await vote(ola, id, created.id, ramiro.id);
    const response = await vote(bartek, id, created.id, market.id);

    expect(response.status).toBe(200);
    const updated = (await response.json()) as PollResponse;
    expect(updated.myOptionId).toBe(market.id);
    expect(updated.voterCount).toBe(3);
    expect(updated.options.map((option) => option.voteCount)).toEqual([2, 1]);
    expect(updated.options[0]?.voterIds.toSorted()).toEqual([kuba.id, ola.id].toSorted());
  });

  test("moves the vote when voting again", async () => {
    const { kuba, id } = await setup();
    const created = await createPoll(kuba, id);
    const [ramiro, market] = created.options;
    if (!ramiro || !market) throw new Error("Poll options missing");

    await vote(kuba, id, created.id, ramiro.id);
    const updated = (await (await vote(kuba, id, created.id, market.id)).json()) as PollResponse;

    expect(updated.myOptionId).toBe(market.id);
    expect(updated.voterCount).toBe(1);
    expect(updated.options.map((option) => option.voteCount)).toEqual([0, 1]);
  });

  test("withdraws a vote", async () => {
    const { kuba, id } = await setup();
    const created = await createPoll(kuba, id);
    const [ramiro] = created.options;
    if (!ramiro) throw new Error("Poll options missing");

    await vote(kuba, id, created.id, ramiro.id);
    const response = await withdrawVote(kuba, id, created.id);

    expect(response.status).toBe(200);
    expect(await response.json()).toMatchObject({ myOptionId: null, voterCount: 0 });
  });

  test("rejects an option from another poll", async () => {
    const { kuba, id } = await setup();
    const created = await createPoll(kuba, id);
    const other = await createPoll(kuba, id);
    const [otherOption] = other.options;
    if (!otherOption) throw new Error("Poll options missing");

    const response = await vote(kuba, id, created.id, otherOption.id);

    expect(response.status).toBe(400);
    expect(await response.json()).toMatchObject({ error: { code: "invalid_option" } });
  });

  test("rejects voting and withdrawing after the poll closes", async () => {
    const { kuba, id } = await setup();
    const created = await createPoll(kuba, id, { ...dinner, closesAt: inOneHour() });
    const [ramiro] = created.options;
    if (!ramiro) throw new Error("Poll options missing");
    await vote(kuba, id, created.id, ramiro.id);
    await closePoll(created.id);

    const responses = await Promise.all([
      vote(kuba, id, created.id, ramiro.id),
      withdrawVote(kuba, id, created.id),
    ]);

    expect(responses.map((response) => response.status)).toEqual([409, 409]);
    expect(await responses[0]?.json()).toMatchObject({ error: { code: "poll_closed" } });
  });

  test("reports a closed poll as closed", async () => {
    const { kuba, id } = await setup();
    const created = await createPoll(kuba, id, { ...dinner, closesAt: inOneHour() });
    await closePoll(created.id);

    const response = await request(`/trips/${id}/polls/${created.id}`, kuba);

    expect(await response.json()).toMatchObject({ status: "closed" });
  });
});

describe("resolving polls", () => {
  test("resolves with the leading option when none is given", async () => {
    const { kuba, ola, id } = await setup();
    const created = await createPoll(kuba, id);
    const [ramiro, market] = created.options;
    if (!ramiro || !market) throw new Error("Poll options missing");
    await vote(kuba, id, created.id, market.id);
    await vote(ola, id, created.id, market.id);

    const response = await resolve(kuba, id, created.id);

    expect(response.status).toBe(200);
    expect(await response.json()).toMatchObject({
      status: "resolved",
      winningOptionId: market.id,
      planDate: null,
    });
  });

  test("resolves with the chosen option and plan day", async () => {
    const { kuba, id } = await setup();
    const created = await createPoll(kuba, id);
    const [, market] = created.options;
    if (!market) throw new Error("Poll options missing");

    const response = await resolve(kuba, id, created.id, {
      optionId: market.id,
      planDate: "2027-05-14",
    });

    expect(await response.json()).toMatchObject({
      status: "resolved",
      winningOptionId: market.id,
      planDate: "2027-05-14",
    });
  });

  test("asks for an option when votes are tied or missing", async () => {
    const { kuba, ola, id } = await setup();
    const withoutVotes = await createPoll(kuba, id);
    const tied = await createPoll(kuba, id);
    const [ramiro, market] = tied.options;
    if (!ramiro || !market) throw new Error("Poll options missing");
    await vote(kuba, id, tied.id, ramiro.id);
    await vote(ola, id, tied.id, market.id);

    const responses = await Promise.all([
      resolve(kuba, id, withoutVotes.id),
      resolve(kuba, id, tied.id),
    ]);

    expect(responses.map((response) => response.status)).toEqual([409, 409]);
    expect(await responses[1]?.json()).toMatchObject({ error: { code: "poll_tied" } });
  });

  test("rejects a plan day outside the trip", async () => {
    const { kuba, id } = await setup();
    const created = await createPoll(kuba, id);
    const [ramiro] = created.options;
    if (!ramiro) throw new Error("Poll options missing");

    const response = await resolve(kuba, id, created.id, {
      optionId: ramiro.id,
      planDate: "2027-05-19",
    });

    expect(response.status).toBe(400);
    expect(await response.json()).toMatchObject({ error: { code: "date_out_of_range" } });
  });

  test("rejects an option from another poll", async () => {
    const { kuba, id } = await setup();
    const created = await createPoll(kuba, id);
    const other = await createPoll(kuba, id);
    const [otherOption] = other.options;
    if (!otherOption) throw new Error("Poll options missing");

    const response = await resolve(kuba, id, created.id, { optionId: otherOption.id });

    expect(response.status).toBe(400);
    expect(await response.json()).toMatchObject({ error: { code: "invalid_option" } });
  });

  test("resolves a poll only once", async () => {
    const { kuba, id } = await setup();
    const created = await createPoll(kuba, id);
    const [ramiro] = created.options;
    if (!ramiro) throw new Error("Poll options missing");
    await resolve(kuba, id, created.id, { optionId: ramiro.id });

    const response = await resolve(kuba, id, created.id, { optionId: ramiro.id });

    expect(response.status).toBe(409);
    expect(await response.json()).toMatchObject({ error: { code: "poll_already_resolved" } });
  });

  test("stops voting once resolved", async () => {
    const { kuba, id } = await setup();
    const created = await createPoll(kuba, id);
    const [ramiro] = created.options;
    if (!ramiro) throw new Error("Poll options missing");
    await resolve(kuba, id, created.id, { optionId: ramiro.id });

    const response = await vote(kuba, id, created.id, ramiro.id);

    expect(response.status).toBe(409);
  });

  test("resolves a closed poll", async () => {
    const { kuba, id } = await setup();
    const created = await createPoll(kuba, id, { ...dinner, closesAt: inOneHour() });
    const [ramiro] = created.options;
    if (!ramiro) throw new Error("Poll options missing");
    await closePoll(created.id);

    const response = await resolve(kuba, id, created.id, { optionId: ramiro.id });

    expect(await response.json()).toMatchObject({ status: "resolved" });
  });
});

describe("managing polls", () => {
  test("lets the author and organizers resolve and delete, but not other participants", async () => {
    const { kuba, ola, bartek, id } = await setup();
    const byOla = await createPoll(ola, id);
    const forOrganizer = await createPoll(ola, id);
    const [option] = byOla.options;
    const [organizerOption] = forOrganizer.options;
    if (!option || !organizerOption) throw new Error("Poll options missing");

    const forbidden = await Promise.all([
      resolve(bartek, id, byOla.id, { optionId: option.id }),
      request(`/trips/${id}/polls/${byOla.id}`, bartek, { method: "DELETE" }),
    ]);
    expect(forbidden.map((response) => response.status)).toEqual([403, 403]);
    expect(await forbidden[0]?.json()).toMatchObject({ error: { code: "forbidden" } });

    const byAuthor = await resolve(ola, id, byOla.id, { optionId: option.id });
    const byOrganizer = await resolve(kuba, id, forOrganizer.id, {
      optionId: organizerOption.id,
    });
    expect([byAuthor.status, byOrganizer.status]).toEqual([200, 200]);
  });

  test("deletes a poll with its votes", async () => {
    const { kuba, ola, id } = await setup();
    const created = await createPoll(ola, id);
    const [ramiro] = created.options;
    if (!ramiro) throw new Error("Poll options missing");
    await vote(ola, id, created.id, ramiro.id);

    const response = await request(`/trips/${id}/polls/${created.id}`, kuba, { method: "DELETE" });

    expect(response.status).toBe(204);
    const list = await request(`/trips/${id}/polls`, kuba);
    expect(await list.json()).toEqual([]);
  });
});
