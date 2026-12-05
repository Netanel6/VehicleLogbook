import { Timestamp } from 'firebase/firestore';
import {
  serviceKinds,
  serviceStages,
  type ServiceEvent,
} from '../domain/ServiceEvent';

function known<T extends string>(
  values: readonly T[],
  value: unknown,
): value is T {
  return values.some((candidate) => candidate === value);
}

function optionalDate(value: unknown): Date | null {
  if (value === undefined) return null;
  if (!(value instanceof Timestamp))
    throw new Error('Invalid service timestamp.');
  return value.toDate();
}

export function decodeServiceEvent(
  id: string,
  value: Record<string, unknown>,
): ServiceEvent {
  const { driverId, plate, kind, place, note, stage, arrivedAt } = value;
  if (
    typeof plate !== 'string' ||
    !/^[0-9]{7,8}$/.test(plate) ||
    !known(serviceKinds, kind) ||
    !known(serviceStages, stage) ||
    typeof place !== 'string' ||
    !place.trim() ||
    place.length > 120 ||
    typeof note !== 'string' ||
    note.length > 500 ||
    !(arrivedAt instanceof Timestamp)
  )
    throw new Error('Invalid service event.');
  const handedOverAt = optionalDate(value.handedOverAt);
  const pickedUpAt = optionalDate(value.pickedUpAt);
  const departedAt = optionalDate(value.departedAt);
  const datesAgree =
    (stage === 'arrived' && !handedOverAt && !pickedUpAt && !departedAt) ||
    (stage === 'handedOver' && handedOverAt && !pickedUpAt && !departedAt) ||
    (stage === 'pickedUp' && handedOverAt && pickedUpAt && !departedAt) ||
    (stage === 'departed' &&
      departedAt &&
      Boolean(handedOverAt) === Boolean(pickedUpAt));
  if (!datesAgree) throw new Error('Invalid service progression.');
  return {
    id,
    ...(typeof driverId === 'string' ? { driverId } : {}),
    plate,
    kind,
    place,
    note,
    stage,
    arrivedAt: arrivedAt.toDate(),
    handedOverAt,
    pickedUpAt,
    departedAt,
  };
}
