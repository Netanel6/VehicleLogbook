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

function optionalMileage(value: unknown): number | undefined {
  if (value === undefined) return undefined;
  if (
    typeof value !== 'number' ||
    !Number.isInteger(value) ||
    value < 0 ||
    value > 9_999_999
  )
    throw new Error('Invalid service mileage.');
  return value;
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
  const arrivalKm = optionalMileage(value.arrivalKm);
  const departureKm = optionalMileage(value.departureKm);
  if (
    departureKm !== undefined &&
    (stage !== 'departed' || departureKm < (arrivalKm ?? 0))
  )
    throw new Error('Invalid service mileage progression.');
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
    ...(arrivalKm === undefined ? {} : { arrivalKm }),
    ...(departureKm === undefined ? {} : { departureKm }),
  };
}
