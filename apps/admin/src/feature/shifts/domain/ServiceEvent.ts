export const serviceKinds = [
  'garage',
  'wash',
  'tires',
  'fuelDevice',
  'other',
] as const;
export const serviceStages = [
  'arrived',
  'handedOver',
  'pickedUp',
  'departed',
] as const;
export type ServiceKind = (typeof serviceKinds)[number];
export type ServiceStage = (typeof serviceStages)[number];

export type ServiceEvent = Readonly<{
  id: string;
  driverId?: string;
  plate: string;
  kind: ServiceKind;
  place: string;
  note: string;
  stage: ServiceStage;
  arrivedAt: Date;
  handedOverAt: Date | null;
  pickedUpAt: Date | null;
  departedAt: Date | null;
  arrivalKm?: number;
  departureKm?: number;
}>;

export const servicePhotoSides = ['front', 'right', 'rear', 'left'] as const;
export type ServicePhotoSide = (typeof servicePhotoSides)[number];
export type ServicePhotoSource = {
  sides(event: ServiceEvent): Promise<readonly ServicePhotoSide[]>;
  image(event: ServiceEvent, side: ServicePhotoSide): Promise<Blob>;
};
