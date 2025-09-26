const std = @import("std");

const c = @cImport(
    @cInclude("clblast_c.h"),
);

pub fn main() !void {
    var gpa_impl: std.heap.DebugAllocator(.{}) = .init;
    const gpa = gpa_impl.allocator();

    var n_platforms: u32 = undefined;
    _ = c.clGetPlatformIDs(0, null, &n_platforms);
    const platforms = try gpa.alloc(c.cl_platform_id, n_platforms);
    defer gpa.free(platforms);
    _ = c.clGetPlatformIDs(n_platforms, platforms.ptr, null);
    std.debug.print("platforms: n={} : {any}\n", .{ n_platforms, platforms });
    const platform = platforms[0];

    var n_devices: u32 = undefined;
    _ = c.clGetDeviceIDs(platform, c.CL_DEVICE_TYPE_ALL, 0, null, &n_devices);
    const devices = try gpa.alloc(c.cl_device_id, n_devices);
    defer gpa.free(devices);
    _ = c.clGetDeviceIDs(platform, c.CL_DEVICE_TYPE_ALL, n_devices, devices.ptr, null);
    std.debug.print("devices: n={} : {any}\n", .{ n_devices, devices });
    for (devices) |device| {
        var name_buf: [128]u8 = undefined;
        var size: usize = 0;
        _ = c.clGetDeviceInfo(device, c.CL_DEVICE_NAME, name_buf.len, &name_buf, &size);
        std.debug.print("Device name: {s}", .{name_buf[0 .. size - 1]});
        var device_type: c.cl_device_type = 0;
        _ = c.clGetDeviceInfo(device, c.CL_DEVICE_TYPE, @sizeOf(c.cl_device_type), &device_type, null);
        if (device_type & c.CL_DEVICE_TYPE_GPU != 0) {
            std.debug.print(" -> GPU\n", .{});
        } else if (device_type & c.CL_DEVICE_TYPE_CPU != 0) {
            std.debug.print(" -> CPU\n", .{});
        } else {
            std.debug.print(" -> UNKNOWN TYPE\n", .{});
        }
    }
    const device = devices[0];

    const context = c.clCreateContext(null, 1, &device, null, null, null);
    defer _ = c.clReleaseContext(context);
    var queue = c.clCreateCommandQueue(context, device, 0, null);
    defer _ = c.clReleaseCommandQueue(queue);

    var rng = std.Random.DefaultPrng.init(1337);
    const rand = rng.random();

    const n_in = 768;
    const n_out = 512;

    const random_matrix = try gpa.alloc(f32, n_in * n_out);
    defer gpa.free(random_matrix);

    for (0..random_matrix.len) |i| random_matrix[i] = rand.float(f32) * @sqrt(768.0);

    const input_vector = try gpa.alloc(f32, n_in);
    defer gpa.free(input_vector);

    for (0..input_vector.len) |i| input_vector[i] = if (rand.boolean()) 1.0 else 0.0;

    const device_random_matrix = c.clCreateBuffer(
        context,
        c.CL_MEM_READ_WRITE,
        random_matrix.len * @sizeOf(f32),
        null,
        null,
    );
    defer _ = c.clReleaseMemObject(device_random_matrix);

    const device_input_vector = c.clCreateBuffer(
        context,
        c.CL_MEM_READ_WRITE,
        n_in * @sizeOf(f32),
        null,
        null,
    );
    defer _ = c.clReleaseMemObject(device_input_vector);

    const device_output_vector = c.clCreateBuffer(
        context,
        c.CL_MEM_READ_WRITE,
        n_out * @sizeOf(f32),
        null,
        null,
    );
    defer _ = c.clReleaseMemObject(device_output_vector);

    _ = c.clEnqueueWriteBuffer(
        queue,
        device_random_matrix,
        c.CL_TRUE,
        0,
        random_matrix.len * @sizeOf(f32),
        random_matrix.ptr,
        0,
        null,
        null,
    );

    _ = c.clEnqueueWriteBuffer(
        queue,
        device_input_vector,
        c.CL_TRUE,
        0,
        input_vector.len * @sizeOf(f32),
        input_vector.ptr,
        0,
        null,
        null,
    );

    for (0..10) |_| {
        var timer = try std.time.Timer.start();

        var event: c.cl_event = undefined;
        _ = c.CLBlastSgemm(
            c.CLBlastLayoutRowMajor,
            c.CLBlastTransposeNo,
            c.CLBlastTransposeNo,
            n_out,
            1,
            n_in,
            1.0,
            device_random_matrix,
            0,
            n_in,
            device_input_vector,
            0,
            1,
            0.0,
            device_output_vector,
            0,
            1,
            &queue,
            &event,
        );
        _ = c.clWaitForEvents(1, &event);
        _ = c.clReleaseEvent(event);

        std.debug.print("{}\n", .{timer.read() / 1_000});
    }
}
