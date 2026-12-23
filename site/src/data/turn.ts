// Made by the turntable scripts: how each device's frames were rendered and cropped. Don't edit by hand.
// lens: focal, distance, centre x and y, tilt, screen's depth and height off the turning axis, yaw and
// roll offsets, screen lean, screen height over width. slide: the crop's centre as the device turns.
export const TURN = {
  phone: { w: 644, h: 1396, top: 46, slide: [600.036, -5.595, -16.327, 5.149], lens: [2800.5494, 4.8875405, 600.00112, 759.95947, -4.7931233, 0.066299041, 0.017098097, -1.1655725e-05, -0.00026374577, -0.001733788, 2.1726016] },
  mac: { w: 1548, h: 1134, top: 341, slide: [1200.0, 390.809, -1.273, -10.412], lens: [5325.7408, 4.750092, 1200.0033, 838.85293, 8.9880957, 0.0054741421, 0.067978347, -0.00057113133, -1.5820049e-05, -0.0004319358, 0.64904875] },
  watch: { w: 1260, h: 1252, top: 435, slide: [1000.0, -369.673, 42.745, 38.492], lens: [3734.0321, 7.4322984, 1000.0001, 1000.056, 7.0010163, 0.19822263, 0.00011427119, 0.00011873248, -0.00011069871, 0.00026172099, 1.2161267] },
};
